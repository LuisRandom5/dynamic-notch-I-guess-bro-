import AppKit
import Combine
import SwiftUI

public enum MusicRepeatMode: Int, CaseIterable {
    case off = 0
    case all = 1
    case one = 2
    
    public var systemImage: String {
        switch self {
        case .off, .all: return "repeat"
        case .one: return "repeat.1"
        }
    }
    
    public var icon: String { systemImage }
    
    public var label: String {
        switch self {
        case .off: return "Desactivado"
        case .all: return "Repetir todo"
        case .one: return "Repetir una"
        }
    }
    
    public var isActive: Bool {
        self != .off
    }
}

public final class MusicService: ObservableObject {
    public static let shared = MusicService()
    
    @Published public private(set) var currentTrack: MusicTrack = .placeholder {
        didSet {
            // Diagnóstico: la misma canción regresando a 0 (al cambiar al escritorio de Spotify, 24 oct)
            if oldValue.title == currentTrack.title, !currentTrack.title.isEmpty,
               oldValue.playbackPosition - currentTrack.playbackPosition > 5 {
                let caller = Thread.callStackSymbols.dropFirst(2).prefix(4)
                    .compactMap { $0.split(separator: " ", omittingEmptySubsequences: true).dropFirst(3).first.map(String.init) }
                    .joined(separator: " ← ")
                DNDLogger.log("Música: el tiempo regresó \(Int(oldValue.playbackPosition)) → \(Int(currentTrack.playbackPosition)) s (\(currentTrack.appSource)) desde \(caller)")
            }
        }
    }
    @Published public private(set) var hasActiveMusic: Bool = false
    
    private var progressTimer: Timer?
    /// El tiempo se calcula desde un punto de referencia (posición y hora) en lugar de sumar +1 s por tic: si la app
    /// se ocupa, el tic se retrasa y el contador se atrasaba para siempre
    private var positionAnchor: (position: TimeInterval, at: Date) = (0, Date())
    private var ticksSinceResync = 0
    private var pauseDebounceTimer: Timer?
    
    private init() {
        setupDistributedNotifications()
        setupNowPlayingService()
        checkActivePlayers()
    }
    
    public func isAppleMusicActuallyPlaying() -> Bool {
        guard NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.Music").first != nil else {
            return false
        }
        let script = "tell application \"Music\" to player state as string"
        if let state = runAppleScript(script)?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
            return state == "playing"
        }
        return false
    }
    
    public func isSpotifyActuallyPlaying() -> Bool {
        guard NSRunningApplication.runningApplications(withBundleIdentifier: "com.spotify.client").first != nil else {
            return false
        }
        let script = "tell application \"Spotify\" to player state as string"
        if let state = runAppleScript(script)?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
            return state == "playing"
        }
        return false
    }
    
    private func setupNowPlayingService() {
        NowPlayingService.shared.onTrackChanged = { [weak self] track, isPlaying in
            guard let self = self else { return }
            
            DispatchQueue.main.async {
                print("[MusicService] Received track: '\(track.title)', isPlaying: \(isPlaying), source: \(track.appSource)")
                
                // Descartar por completo notificaciones y chats web (WhatsApp, Telegram, Slack)
                // para que jamás sustituyan la pista actual ni borren su carátula
                let lowTitle = track.title.lowercased()
                if lowTitle.contains("whatsapp") || lowTitle.contains("notification") || lowTitle.contains("telegram") || lowTitle.contains("slack") {
                    return
                }
                
                // Un reel o un video encima de tu música no la quita de la isla
                if Self.musicKeepsItsPlace(current: self.currentTrack, isElsewhere: PlaybackLocation.shared.isElsewhere, incoming: track) {
                    self.confirmMusicStillPlays()
                    return
                }
                
                var resolvedTrack = track
                if resolvedTrack.appSource == "Spotify" || resolvedTrack.artwork == nil {
                    // La de Spotify se pide a Spotify: la de "Ahora suena" puede ser todavía la de la canción anterior
                    resolvedTrack.artwork = self.knownArtwork(for: resolvedTrack)
                } else if let art = resolvedTrack.artwork {
                    ArtworkResolverService.shared.store(art, for: SongIdentity(resolvedTrack))
                }
                if resolvedTrack.artwork == nil && !resolvedTrack.title.isEmpty {
                    // Después de publicar la canción (abajo)
                    DispatchQueue.main.async { self.loadArtwork(for: resolvedTrack) }
                }
                
                if isPlaying && !resolvedTrack.title.isEmpty {
                    // Cancelar cualquier temporizador de pausa pendiente por micro-cortes
                    self.pauseDebounceTimer?.invalidate()
                    self.pauseDebounceTimer = nil
                    
                    if self.currentTrack.title != resolvedTrack.title {
                        AudioSpectrumEngine.shared.resetEnvelopes()
                    }
                    
                    self.currentTrack = resolvedTrack
                    if !self.hasActiveMusic {
                        self.hasActiveMusic = true
                    }
                    AppState.shared.reconcileCompactMode()
                    self.updateProgressTimer(isPlaying: true)
                } else if !isPlaying {
                    AudioSpectrumEngine.shared.resetEnvelopes()
                    // Si ya teníamos música activa, evitar que un frame espurio o cambio de foco
                    // apague inmediatamente el minirreproductor al lado del notch.
                    if self.hasActiveMusic {
                        // 1. Si la fuente es Apple Music o Spotify, verificar si la app sigue reproduciendo
                        let src = self.currentTrack.appSource
                        if (src == "Apple Music" || track.appSource == "Apple Music") && self.isAppleMusicActuallyPlaying() {
                            return
                        }
                        if (src == "Spotify" || track.appSource == "Spotify") && self.isSpotifyActuallyPlaying() {
                            return
                        }
                        
                        // 2. Debounce rápido (0.35s) antes de confirmar la pausa real (evita parpadeos momentáneos)
                        if self.pauseDebounceTimer == nil {
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                                NowPlayingService.shared.refreshNowPlaying()
                            }
                            self.pauseDebounceTimer = Timer.scheduledTimer(withTimeInterval: 0.35, repeats: false) { [weak self] _ in
                                guard let self = self else { return }
                                self.pauseDebounceTimer = nil
                                
                                // Re-verificar estado nativo
                                if (self.currentTrack.appSource == "Apple Music" || track.appSource == "Apple Music") && self.isAppleMusicActuallyPlaying() {
                                    return
                                }
                                if (self.currentTrack.appSource == "Spotify" || track.appSource == "Spotify") && self.isSpotifyActuallyPlaying() {
                                    return
                                }
                                
                                // Lo que se calló era un reel o un video: ¿tu música seguía sonando abajo? macOS no lo dice (el
                                // lugar de "Ahora suena" se queda con el navegador hasta que Spotify cambie de canción)
                                self.recoverPlayingMusic { found in
                                    guard !found, self.pauseDebounceTimer == nil else { return }
                                    print("[MusicService] Pausa confirmada tras debounce. Desactivando minirreproductor.")
                                    if !resolvedTrack.title.isEmpty {
                                        var updated = resolvedTrack
                                        updated.isPlaying = false
                                        self.currentTrack = updated
                                    } else {
                                        self.currentTrack.isPlaying = false
                                    }
                                    self.hasActiveMusic = false
                                    self.updateProgressTimer(isPlaying: false)
                                }
                            }
                        }
                    } else {
                        if !resolvedTrack.title.isEmpty {
                            var updated = resolvedTrack
                            updated.isPlaying = false
                            self.currentTrack = updated
                        } else {
                            self.currentTrack.isPlaying = false
                        }
                    }
                }
            }
        }
        NowPlayingService.shared.refreshNowPlaying()
    }
    
    // MARK: - Música y otra cosa sonando a la vez

    static func isMusicPlayer(_ source: String) -> Bool { ["Spotify", "Apple Music", "Music"].contains(source) }

    /// Con la música sonando en otro aparato (la consola), lo que se oye en la Mac es lo otro: ahí sí toma la isla
    static func musicKeepsItsPlace(current: MusicTrack, isElsewhere: Bool, incoming: MusicTrack) -> Bool {
        isMusicPlayer(current.appSource) && current.isPlaying && !isElsewhere && !isMusicPlayer(incoming.appSource)
    }

    private var lastMusicCheck = Date.distantPast

    /// Por si el reproductor se cerró sin avisar: si ya no suena, se deja pasar lo que haya
    private func confirmMusicStillPlays() {
        guard Date().timeIntervalSince(lastMusicCheck) > 5 else { return }
        lastMusicCheck = Date()
        recoverPlayingMusic { [weak self] found in
            guard let self, !found, Self.isMusicPlayer(self.currentTrack.appSource) else { return }
            DNDLogger.log("Música: el reproductor ya no suena; se muestra lo que esté sonando")
            self.currentTrack.isPlaying = false
            self.hasActiveMusic = false
            self.updateProgressTimer(isPlaying: false)
            NowPlayingService.shared.refreshNowPlaying()
        }
    }

    /// Busca un reproductor que esté sonando de verdad y lo pone en la isla. Contesta en el hilo principal.
    private func recoverPlayingMusic(then: @escaping (Bool) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self else { return }
            let track = self.playingTrack(app: "Spotify", bundleId: "com.spotify.client", source: "Spotify")
                ?? self.playingTrack(app: "Music", bundleId: "com.apple.Music", source: "Apple Music")
            DispatchQueue.main.async {
                guard var track else { return then(false) }
                track.artwork = self.knownArtwork(for: track)
                if !SongIdentity(track).isSameSong(as: SongIdentity(self.currentTrack)) || !self.currentTrack.isPlaying {
                    DNDLogger.log("Música: \(track.appSource) seguía sonando; regresa a la isla")
                    AudioSpectrumEngine.shared.resetEnvelopes()
                    self.currentTrack = track
                    self.hasActiveMusic = true
                    self.updateProgressTimer(isPlaying: true)
                    AppState.shared.reconcileCompactMode()
                    if track.artwork == nil { self.loadArtwork(for: track) }
                }
                then(true)
            }
        }
    }

    private func playingTrack(app: String, bundleId: String, source: String) -> MusicTrack? {
        // Sin abrirlo: un `tell application` a una app cerrada la abre
        guard !NSRunningApplication.runningApplications(withBundleIdentifier: bundleId).isEmpty else { return nil }
        let script = """
        tell application "\(app)"
            if player state is playing then
                return {name of current track, artist of current track, album of current track, player position as string, duration of current track as string}
            end if
        end tell
        """
        var error: NSDictionary?
        guard let result = NSAppleScript(source: script)?.executeAndReturnError(&error), error == nil, result.numberOfItems == 5,
              let title = result.atIndex(1)?.stringValue, !title.isEmpty else { return nil }
        func number(_ index: Int) -> Double? { result.atIndex(index)?.stringValue.flatMap { Double($0.replacingOccurrences(of: ",", with: ".")) } }
        return MusicTrack(title: title, artist: result.atIndex(2)?.stringValue ?? "", album: result.atIndex(3)?.stringValue ?? "", artwork: nil,
                          isPlaying: true, playbackPosition: number(4) ?? 0,
                          duration: source == "Spotify" ? Self.spotifySeconds(number(5)) : (number(5) ?? 180), appSource: source)
    }

    private func setupDistributedNotifications() {
        let center = DistributedNotificationCenter.default()
        
        // Listen to Apple Music
        center.addObserver(
            forName: NSNotification.Name("com.apple.Music.playerInfo"),
            object: nil,
            queue: .main
        ) { [weak self] notification in
            self?.handleAppleMusicNotification(notification)
        }
        
        // Listen to Spotify
        center.addObserver(
            forName: NSNotification.Name("com.spotify.client.PlaybackStateChanged"),
            object: nil,
            queue: .main
        ) { [weak self] notification in
            self?.handleSpotifyNotification(notification)
        }
    }
    
    // MARK: - Carátula

    /// La que ya se tiene de ESTA canción (mismo título y artista; el título solo confundía canciones con el mismo nombre)
    private func knownArtwork(for track: MusicTrack) -> NSImage? {
        let song = SongIdentity(track)
        if let current = currentTrack.artwork, song.isSameSong(as: SongIdentity(currentTrack)) { return current }
        return ArtworkResolverService.shared.cachedArtwork(for: song)
    }

    /// Consigue la que falta: primero la del reproductor (exacta), al final buscándola por nombre
    private func loadArtwork(for track: MusicTrack, isRetry: Bool = false) {
        let song = SongIdentity(track)
        guard ArtworkResolverService.shared.beginAttempt(for: song) else { return }
        let search = { [weak self] in
            ArtworkResolverService.shared.search(title: track.title, artist: track.artist, album: track.album) { image in
                if let image {
                    self?.applyArtwork(image, for: track)
                    return
                }
                // Sin internet un momento: se intenta otra vez mientras siga sonando
                DispatchQueue.main.asyncAfter(deadline: .now() + 25) {
                    guard let self, self.currentTrack.artwork == nil, self.currentTrack.isPlaying,
                          song.isSameSong(as: SongIdentity(self.currentTrack)) else { return }
                    self.loadArtwork(for: track)
                }
            }
        }
        switch track.appSource {
        case "Spotify":
            guard let source = spotifyArtworkSource() else { return search() }
            guard SongIdentity.normalized(source.title) == song.title else {
                // O ya va en otra (que trae su propio aviso), o Spotify todavía contesta con la anterior: una vez más
                ArtworkResolverService.shared.forgetAttempt(for: song)
                guard !isRetry else { return }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { [weak self] in
                    guard let self, song.isSameSong(as: SongIdentity(self.currentTrack)), self.currentTrack.artwork == nil else { return }
                    self.loadArtwork(for: track, isRetry: true)
                }
                return
            }
            guard let url = source.url else { return search() } // archivos locales
            ArtworkResolverService.shared.download(url, for: song) { [weak self] image in
                if let image { self?.applyArtwork(image, for: track) } else { search() }
            }
        case "Apple Music", "Music":
            guard let image = fetchAppleMusicArtwork(title: track.title) else { return search() }
            ArtworkResolverService.shared.store(image, for: song)
            applyArtwork(image, for: track)
        default:
            search()
        }
    }

    /// Sólo si sigue sonando esa canción: la descarga pudo terminar después de cambiarla
    func applyArtwork(_ image: NSImage, for track: MusicTrack) {
        guard SongIdentity(track).isSameSong(as: SongIdentity(currentTrack)) else { return }
        currentTrack.artwork = image
    }
    
    private func handleAppleMusicNotification(_ notification: Notification) {
        guard let userInfo = notification.userInfo else { return }
        
        let playerState = userInfo["Player State"] as? String ?? ""
        let isPlaying = playerState.caseInsensitiveCompare("Playing") == .orderedSame
        let title = userInfo["Name"] as? String ?? "Desconocido"
        let artist = userInfo["Artist"] as? String ?? "Desconocido"
        let album = userInfo["Album"] as? String ?? ""
        let totalTimeMs = userInfo["Total Time"] as? Double ?? 180000.0
        
        // Sincronizar posición real
        let position = fetchCurrentPlaybackPosition(app: "Apple Music")
        self.pauseDebounceTimer?.invalidate()
        self.pauseDebounceTimer = nil
        
        var track = MusicTrack(
            title: title,
            artist: artist,
            album: album,
            artwork: nil,
            isPlaying: isPlaying,
            playbackPosition: position,
            duration: totalTimeMs / 1000.0,
            appSource: "Apple Music"
        )
        track.artwork = knownArtwork(for: track)
        self.currentTrack = track
        if track.artwork == nil { loadArtwork(for: track) }
        self.hasActiveMusic = isPlaying
        updateProgressTimer(isPlaying: isPlaying)
        
        if isPlaying {
            DispatchQueue.main.async {
                AppState.shared.reconcileCompactMode()
            }
        } else {
            // Si abajo sonaba un video, ahora sí toma su lugar
            NowPlayingService.shared.refreshNowPlaying()
        }
    }
    
    private func handleSpotifyNotification(_ notification: Notification) {
        guard let userInfo = notification.userInfo else { return }
        
        let playerState = userInfo["Player State"] as? String ?? ""
        let isPlaying = playerState.caseInsensitiveCompare("Playing") == .orderedSame
        let title = userInfo["Name"] as? String ?? "Desconocido"
        let artist = userInfo["Artist"] as? String ?? "Desconocido"
        let album = userInfo["Album"] as? String ?? ""
        let durationSec = Self.spotifySeconds((userInfo["Duration"] as? NSNumber)?.doubleValue)
        
        // La posición viene en la misma notificación (segundos); si no, se pregunta
        let position = (userInfo["Playback Position"] as? NSNumber)?.doubleValue ?? fetchCurrentPlaybackPosition(app: "Spotify")
        self.pauseDebounceTimer?.invalidate()
        self.pauseDebounceTimer = nil
        
        var track = MusicTrack(
            title: title,
            artist: artist,
            album: album,
            artwork: nil,
            isPlaying: isPlaying,
            playbackPosition: position,
            duration: durationSec,
            appSource: "Spotify"
        )
        track.artwork = knownArtwork(for: track)
        self.currentTrack = track
        if track.artwork == nil { loadArtwork(for: track) }
        self.hasActiveMusic = isPlaying
        updateProgressTimer(isPlaying: isPlaying)
        
        if isPlaying {
            DispatchQueue.main.async {
                AppState.shared.reconcileCompactMode()
            }
        } else {
            // Si abajo sonaba un video, ahora sí toma su lugar
            NowPlayingService.shared.refreshNowPlaying()
        }
    }
    
    public func openMusicApp() {
        if currentTrack.appSource == "Spotify" {
            if let appUrl = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.spotify.client") {
                NSWorkspace.shared.openApplication(at: appUrl, configuration: NSWorkspace.OpenConfiguration())
            }
        } else if currentTrack.appSource == "Apple Music" {
            if let appUrl = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Music") {
                NSWorkspace.shared.openApplication(at: appUrl, configuration: NSWorkspace.OpenConfiguration())
            } else if let url = URL(string: "music://") {
                NSWorkspace.shared.open(url)
            }
        } else {
            NowPlayingService.shared.openActiveApp()
        }
    }
    
    public func togglePlayPause() {
        // Para YouTube, navegadores y reproductores externos, usamos MediaRemote universal
        if currentTrack.appSource != "Apple Music" && currentTrack.appSource != "Spotify" {
            if NowPlayingService.shared.togglePlayPause() {
                currentTrack.isPlaying.toggle()
                hasActiveMusic = currentTrack.isPlaying
                updateProgressTimer(isPlaying: currentTrack.isPlaying)
                return
            }
        }
        
        if currentTrack.appSource == "Spotify" {
            runAppleScript("tell application \"Spotify\" to playpause")
        } else if currentTrack.appSource == "Apple Music" {
            runAppleScript("tell application \"Music\" to playpause")
        } else {
            // Simulated toggle
            currentTrack.isPlaying.toggle()
            hasActiveMusic = currentTrack.isPlaying
            updateProgressTimer(isPlaying: currentTrack.isPlaying)
        }
    }
    
    @Published public var isShuffle: Bool = false
    @Published public var repeatMode: MusicRepeatMode = .off
    
    public func toggleShuffle() {
        if currentTrack.appSource == "Spotify" {
            let script = """
            tell application "Spotify"
                set shuffling to not shuffling
                return shuffling
            end tell
            """
            if let result = runAppleScript(script) {
                isShuffle = result.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "true"
            } else {
                isShuffle.toggle()
            }
        } else if currentTrack.appSource == "Apple Music" {
            let script = """
            tell application "Music"
                set shuffle enabled to not shuffle enabled
                return shuffle enabled
            end tell
            """
            if let result = runAppleScript(script) {
                isShuffle = result.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "true"
            } else {
                isShuffle.toggle()
            }
        } else {
            _ = NowPlayingService.shared.toggleShuffle()
            isShuffle.toggle()
        }
    }
    
    public func toggleRepeat() {
        let nextRaw = (repeatMode.rawValue + 1) % MusicRepeatMode.allCases.count
        let nextMode = MusicRepeatMode(rawValue: nextRaw) ?? .off
        repeatMode = nextMode
        
        if currentTrack.appSource == "Spotify" {
            let shouldRepeat = nextMode != .off
            let script = """
            tell application "Spotify"
                set repeating to \(shouldRepeat ? "true" : "false")
            end tell
            """
            runAppleScript(script)
        } else if currentTrack.appSource == "Apple Music" {
            let appleMode: String
            switch nextMode {
            case .off: appleMode = "off"
            case .all: appleMode = "all"
            case .one: appleMode = "one"
            }
            let script = """
            tell application "Music"
                set song repeat to \(appleMode)
            end tell
            """
            runAppleScript(script)
        } else {
            _ = NowPlayingService.shared.toggleRepeat()
        }
    }
    
    public func nextTrack() {
        AudioSpectrumEngine.shared.resetEnvelopes()
        if currentTrack.appSource == "Spotify" {
            runAppleScript("tell application \"Spotify\" to next track")
        } else if currentTrack.appSource == "Apple Music" {
            runAppleScript("tell application \"Music\" to next track")
        } else {
            _ = NowPlayingService.shared.nextTrack()
        }
    }
    
    public func previousTrack() {
        AudioSpectrumEngine.shared.resetEnvelopes()
        if currentTrack.appSource == "Spotify" {
            runAppleScript("tell application \"Spotify\" to previous track")
        } else if currentTrack.appSource == "Apple Music" {
            runAppleScript("tell application \"Music\" to previous track")
        } else {
            _ = NowPlayingService.shared.previousTrack()
        }
    }
    
    public func seek(to position: TimeInterval) {
        currentTrack.playbackPosition = position
        positionAnchor = (position, Date())
        if currentTrack.appSource == "Apple Music" || currentTrack.appSource == "Music" {
            runAppleScript("tell application \"Music\" to set player position to \(Int(position))")
        } else if currentTrack.appSource == "Spotify" {
            runAppleScript("tell application \"Spotify\" to set player position to \(Int(position))")
        }
    }
    
    public func setDemoTrack(_ track: MusicTrack) {
        self.currentTrack = track
        self.hasActiveMusic = track.isPlaying
        updateProgressTimer(isPlaying: track.isPlaying)
    }
    
    private func resyncPosition() {
        let source = currentTrack.appSource
        let app: String
        if source == "Spotify" { app = "Spotify" }
        else if source == "Apple Music" || source == "Music" { app = "Music" }
        else { return }
        let title = currentTrack.title
        DispatchQueue.global(qos: .utility).async { [weak self] in
            guard let self else { return }
            let real = self.fetchCurrentPlaybackPosition(app: app)
            DispatchQueue.main.async {
                // 0 también es lo que se devuelve si falla la pregunta: no se toma si ya iba avanzada
                guard self.currentTrack.title == title, self.currentTrack.isPlaying,
                      real > 0 || self.currentTrack.playbackPosition < 3 else { return }
                if abs(real - self.currentTrack.playbackPosition) > 1.5 {
                    DNDLogger.log("Música: posición corregida \(Int(self.currentTrack.playbackPosition)) → \(Int(real)) s (\(app))")
                    self.currentTrack.playbackPosition = real
                }
                self.positionAnchor = (real, Date())
            }
        }
    }

    private func updateProgressTimer(isPlaying: Bool) {
        progressTimer?.invalidate()
        progressTimer = nil
        
        positionAnchor = (currentTrack.playbackPosition, Date())
        ticksSinceResync = 0
        if isPlaying {
            progressTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
                guard let self = self else { return }
                let now = Date()
                let position = min(self.currentTrack.duration, self.positionAnchor.position + now.timeIntervalSince(self.positionAnchor.at))
                if abs(position - self.currentTrack.playbackPosition) >= 0.5 {
                    self.currentTrack.playbackPosition = position
                }
                // Cada 10 s se pregunta a Spotify / Música dónde va de verdad (corrige lo que llegue atrasado)
                self.ticksSinceResync += 1
                if self.ticksSinceResync >= 10 {
                    self.ticksSinceResync = 0
                    self.resyncPosition()
                }
            }
        }
    }
    
    /// Con el nombre, para no ponerle la portada de la siguiente si cambió justo ahora
    private func fetchAppleMusicArtwork(title: String) -> NSImage? {
        let script = """
        tell application "Music"
            if exists (current track) then
                try
                    return {name of current track, raw data of artwork 1 of current track}
                end try
            end if
        end tell
        """
        var error: NSDictionary?
        guard let result = NSAppleScript(source: script)?.executeAndReturnError(&error), error == nil, result.numberOfItems == 2,
              SongIdentity.normalized(result.atIndex(1)?.stringValue ?? "") == SongIdentity.normalized(title),
              let data = result.atIndex(2)?.data else { return nil }
        return NSImage.decodedImage(from: data)
    }
    
    /// La canción que Spotify tiene puesta y la dirección de su portada (nil en archivos locales)
    private func spotifyArtworkSource() -> (title: String, url: URL?)? {
        // Sin `exists`: Spotify no lo entiende y contesta con un error (por eso su portada nunca se usaba)
        let script = """
        tell application "Spotify"
            return {name of current track, artwork url of current track}
        end tell
        """
        var error: NSDictionary?
        guard let result = NSAppleScript(source: script)?.executeAndReturnError(&error), error == nil, result.numberOfItems == 2,
              let title = result.atIndex(1)?.stringValue else {
            DNDLogger.log("Carátula: Spotify no contestó: \(error?[NSAppleScript.errorMessage] ?? "")")
            return nil
        }
        let url = result.atIndex(2)?.stringValue.flatMap(URL.init(string:)).flatMap { $0.scheme?.hasPrefix("http") == true ? $0 : nil }
        return (title, url)
    }
    
    public func fetchCurrentPlaybackPosition(app: String) -> TimeInterval {
        if app == "Spotify" {
            let script = "tell application \"Spotify\" to player position"
            if let str = runAppleScript(script), let pos = Double(str.replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespacesAndNewlines)) {
                return pos
            }
        } else {
            let script = "tell application \"Music\" to player position"
            if let str = runAppleScript(script), let pos = Double(str.replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespacesAndNewlines)) {
                return pos
            }
        }
        return 0
    }
    
    /// Spotify da la duración en milisegundos (138411 = 2:18), en sus avisos y por AppleScript; Música, en segundos.
    /// Tomada como segundos, una canción "duraba" 38 h y la barra casi no avanzaba.
    static func spotifySeconds(_ milliseconds: Double?) -> Double {
        guard let milliseconds, milliseconds > 0 else { return 180 }
        return milliseconds / 1000
    }

    private func checkActivePlayers() {
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self = self else { return }
            if self.hasActiveMusic { return }
            
            // Check Apple Music first
            if NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.Music").first != nil {
                let script = """
                tell application "Music"
                    if player state is not stopped then
                        return {player state as string, name of current track, artist of current track, album of current track, player position as string, duration of current track as string}
                    end if
                end tell
                """
                if let scriptObj = NSAppleScript(source: script) {
                    var error: NSDictionary?
                    let desc = scriptObj.executeAndReturnError(&error)
                    if error == nil && desc.numberOfItems >= 6 {
                        let state = desc.atIndex(1)?.stringValue ?? ""
                        let isPlaying = state.lowercased() == "playing"
                        let title = desc.atIndex(2)?.stringValue ?? "Desconocido"
                        let artist = desc.atIndex(3)?.stringValue ?? "Desconocido"
                        let album = desc.atIndex(4)?.stringValue ?? ""
                        let posStr = desc.atIndex(5)?.stringValue?.replacingOccurrences(of: ",", with: ".") ?? "0"
                        let durStr = desc.atIndex(6)?.stringValue?.replacingOccurrences(of: ",", with: ".") ?? "180"
                        let pos = Double(posStr) ?? 0
                        let dur = Double(durStr) ?? 180
                        
                        DispatchQueue.main.async {
                            var track = MusicTrack(
                                title: title,
                                artist: artist,
                                album: album,
                                artwork: nil,
                                isPlaying: isPlaying,
                                playbackPosition: pos,
                                duration: dur,
                                appSource: "Apple Music"
                            )
                            track.artwork = self.knownArtwork(for: track)
                            self.currentTrack = track
                            self.hasActiveMusic = isPlaying
                            self.updateProgressTimer(isPlaying: isPlaying)
                            if track.artwork == nil { self.loadArtwork(for: track) }
                        }
                        return
                    }
                }
            }
            
            // Check Spotify
            if NSRunningApplication.runningApplications(withBundleIdentifier: "com.spotify.client").first != nil {
                let script = """
                tell application "Spotify"
                    if player state is not stopped then
                        return {player state as string, name of current track, artist of current track, album of current track, player position as string, duration of current track as string}
                    end if
                end tell
                """
                if let scriptObj = NSAppleScript(source: script) {
                    var error: NSDictionary?
                    let desc = scriptObj.executeAndReturnError(&error)
                    if error == nil && desc.numberOfItems >= 6 {
                        let state = desc.atIndex(1)?.stringValue ?? ""
                        let isPlaying = state.lowercased() == "playing"
                        let title = desc.atIndex(2)?.stringValue ?? "Desconocido"
                        let artist = desc.atIndex(3)?.stringValue ?? "Desconocido"
                        let album = desc.atIndex(4)?.stringValue ?? ""
                        let posStr = desc.atIndex(5)?.stringValue?.replacingOccurrences(of: ",", with: ".") ?? "0"
                        let durStr = desc.atIndex(6)?.stringValue?.replacingOccurrences(of: ",", with: ".") ?? "180"
                        let pos = Double(posStr) ?? 0
                        let dur = Self.spotifySeconds(Double(durStr))
                        
                        DispatchQueue.main.async {
                            var track = MusicTrack(
                                title: title,
                                artist: artist,
                                album: album,
                                artwork: nil,
                                isPlaying: isPlaying,
                                playbackPosition: pos,
                                duration: dur,
                                appSource: "Spotify"
                            )
                            track.artwork = self.knownArtwork(for: track)
                            self.currentTrack = track
                            self.hasActiveMusic = isPlaying
                            self.updateProgressTimer(isPlaying: isPlaying)
                            if track.artwork == nil { self.loadArtwork(for: track) }
                        }
                    }
                }
            }
        }
    }
    
    @discardableResult
    private func runAppleScript(_ source: String) -> String? {
        var error: NSDictionary?
        let script = NSAppleScript(source: source)
        let output = script?.executeAndReturnError(&error)
        return output?.stringValue
    }
}
