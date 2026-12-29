import SwiftUI
import AppKit
import Combine

/// Reproductor de pantalla completa en la pantalla bloqueada, con el lenguaje visual de Apple Music:
/// - Tipografía SF Pro (la del sistema, la misma de Apple Music), sin la variante redondeada.
/// - Fondo de degradado animado con los colores de la carátula.
/// - Columna izquierda: carátula, título/artista, barra de progreso y controles de transporte con
///   animaciones de símbolo (pausa ↔ reproducir, rebote en anterior/siguiente) y estado de presión.
/// - Columna derecha: letras sincronizadas grandes y en negritas; la línea actual en blanco y el resto
///   atenuado, con desplazamiento suave y puntos "•••" en las partes instrumentales.
public struct AmbientMusicCanvasView: View {
    @ObservedObject var musicService = MusicService.shared
    @ObservedObject var lyricsService = LyricsService.shared
    @ObservedObject var appState = AppState.shared

    public var onDismiss: (() -> Void)?
    /// En la pantalla bloqueada: espacio de nombres compartido con el reproductor compacto, para que la
    /// carátula y la superficie se transformen de una presentación a la otra (matchedGeometryEffect)
    public var namespace: Namespace.ID?
    /// Abre el selector de salida de audio (pantalla bloqueada); sin él no se muestra el botón
    public var onShowRoutes: (() -> Void)?
    @ObservedObject private var audioService = AudioDeviceService.shared

    @State private var isSeeking: Bool = false
    @State private var seekProgress: Double = 0.0
    @State private var isHoveringProgress: Bool = false
    @State private var currentDate: Date = Date()
    @State private var previousTick: Int = 0
    @State private var nextTick: Int = 0
    /// El reloj y las letras aparecen cuando la carátula y el fondo ya van llegando a su lugar
    @State private var contentRevealed: Bool = false

    private let clockTimer = Timer.publish(every: 1.0, on: .main, in: .common).autoconnect()

    public init(namespace: Namespace.ID? = nil, onShowRoutes: (() -> Void)? = nil, onDismiss: (() -> Void)? = nil) {
        self.namespace = namespace
        self.onShowRoutes = onShowRoutes
        self.onDismiss = onDismiss
    }
    
    /// Negro OLED: fondo negro puro (los colores sólo vienen de la carátula y las letras)
    private var isOLED: Bool {
        appState.lockScreenRenderMode == .pureOLED || appState.effectiveAppearanceMode == .pureOLED
    }

    private var track: MusicTrack { musicService.currentTrack }
    
    private static let clockFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        return f
    }()

    private var primaryColor: Color {
        track.artwork.map { ArtworkGradientCache.colors(for: $0).top } ?? Color(red: 0.20, green: 0.30, blue: 0.62)
    }

    private var secondaryColor: Color {
        track.artwork.map { ArtworkGradientCache.colors(for: $0).bottom } ?? Color(red: 0.42, green: 0.20, blue: 0.58)
    }

    /// Con letra a la vista: la que tiene la canción y si la quieres ver
    private var showsLyrics: Bool { appState.showsBigLyrics && hasLyrics }
    /// Mientras se busca, se conserva el lugar: si no, los controles brincarían en cada canción
    private var hasLyrics: Bool { lyricsService.isLoading || !lyricsService.lines.isEmpty }
    /// La portada llena la pantalla (LivingCoverView)
    private var showsLivingCover: Bool { appState.usesLivingCover && track.artwork != nil && LivingCoverView.isAvailable }

    public var body: some View {
        ZStack {
            AmbientArtworkBackground(primary: primaryColor, secondary: secondaryColor, isOLED: isOLED)
                // La superficie del reproductor compacto crece hasta ser este fondo
                .lockMatched("lock.surface", namespace)

            if showsLivingCover, let artwork = track.artwork {
                GeometryReader { geo in
                    // Junto a la letra se recorre para que lo importante de la portada quede de su lado
                    LivingCoverView(image: artwork, isPlaying: track.isPlaying, center: showsLyrics ? min(0.5, 0.46 * geo.size.height / geo.size.width) : 0.5)
                }
                .overlay { livingCoverShade }
                .ignoresSafeArea()
                .transition(.opacity)
            }

            VStack(spacing: 0) {
                clockHeader
                    .padding(.top, 58)
                    .opacity(contentRevealed ? 1 : 0)

                HStack(alignment: .center, spacing: 0) {
                    playerColumn
                        .frame(width: 380)
                        .frame(maxHeight: .infinity, alignment: showsLivingCover ? .bottom : .center)
                    if showsLyrics {
                        // Con la portada llenando la pantalla, la letra se va a la orilla para no taparla
                        if showsLivingCover { Spacer(minLength: 72) } else { Color.clear.frame(width: 72, height: 1) }
                        lyricsColumn
                            .frame(width: 560)
                            .opacity(contentRevealed ? 1 : 0)
                            .offset(y: contentRevealed ? 0 : 18)
                            .transition(.asymmetric(insertion: .opacity.combined(with: .offset(x: 40)).animation(.spring(response: 0.55, dampingFraction: 0.86).delay(0.08)),
                                                    removal: .opacity.animation(.easeOut(duration: 0.2))))
                    }
                }
                .frame(maxHeight: .infinity)
                .padding(.horizontal, showsLivingCover ? 84 : 48)
                .padding(.bottom, 40)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            cornerButtons
        }
        .animation(.spring(response: 0.6, dampingFraction: 0.86), value: showsLyrics)
        .animation(.easeInOut(duration: 0.5), value: showsLivingCover)
        .environment(\.colorScheme, .dark)
        .onReceive(clockTimer) { currentDate = $0 }
        .onAppear {
            guard namespace != nil, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {
                contentRevealed = true
                return
            }
            withAnimation(.easeOut(duration: 0.38).delay(0.18)) { contentRevealed = true }
        }
    }

    // MARK: - Reloj

    private var clockHeader: some View {
        VStack(spacing: 2) {
            Text(Self.clockFormatter.string(from: currentDate))
                .font(.system(size: 76, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(.white)
            Text(currentDate, format: .dateTime.weekday(.wide).day().month(.wide))
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(.white.opacity(0.72))
        }
        .shadow(color: .black.opacity(0.25), radius: 12, y: 3)
    }

    // MARK: - Columna del reproductor

    private var playerColumn: some View {
        VStack(alignment: .leading, spacing: 22) {
            if !showsLivingCover { artwork }

            // Como el reproductor de la pantalla bloqueada de iOS: título y artista centrados, el indicador de
            // audio pequeño arriba a la derecha
            VStack(spacing: 3) {
                Text(track.title.isEmpty ? "Sin reproducción" : track.title)
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Text(track.artist)
                    .font(.system(size: 18, weight: .regular))
                    .foregroundStyle(.white.opacity(0.62))
                    .lineLimit(1)
            }
            .padding(.horizontal, 44)
            .frame(maxWidth: .infinity)
            .overlay(alignment: .topTrailing) {
                AudioVisualizer(isPlaying: track.isPlaying, colorMode: .fromArtwork(track.artwork), isOnLockScreen: true)
                    .frame(width: 26, height: 14)
                    .padding(.top, 5)
            }

            scrubber
            transportControls
                .frame(maxWidth: .infinity)
        }
    }

    /// Oscurece sólo donde hay texto, para que se lea sobre cualquier portada
    private var livingCoverShade: some View {
        ZStack {
            LinearGradient(stops: [.init(color: .black.opacity(0.42), location: 0), .init(color: .clear, location: 0.3),
                                   .init(color: .clear, location: 0.52), .init(color: .black.opacity(0.72), location: 1)],
                           startPoint: .top, endPoint: .bottom)
            LinearGradient(stops: [.init(color: .clear, location: 0.36), .init(color: .black.opacity(0.5), location: 0.72)],
                           startPoint: .leading, endPoint: .trailing)
                .opacity(showsLyrics ? 1 : 0)
        }
        .allowsHitTesting(false)
    }

    private var artwork: some View {
        let size: CGFloat = 380
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        return Group {
            if let art = track.artwork {
                Image(nsImage: art)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
            } else {
                ZStack {
                    LinearGradient(colors: [primaryColor, secondaryColor], startPoint: .topLeading, endPoint: .bottomTrailing)
                    Image(systemName: "music.note")
                        .font(.system(size: 72, weight: .light))
                        .foregroundStyle(.white.opacity(0.6))
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(shape)
        .lockMatched("lock.artwork", namespace)
        .shadow(color: .black.opacity(0.35), radius: 28, y: 14)
        // Como en Apple Music: la carátula se encoge un poco en pausa
        .scaleEffect(track.isPlaying ? 1.0 : 0.88)
        .animation(.spring(response: 0.5, dampingFraction: 0.82), value: track.isPlaying)
        .contentShape(shape)
        .onTapGesture {
            onDismiss?()
        }
        .help("Toca para volver a la tarjeta de música")
    }

    private var scrubber: some View {
        TimelineView(.animation(minimumInterval: 1 / 10, paused: !track.isPlaying || isSeeking)) { _ in
            let duration = max(track.duration, 0.001)
            let position = isSeeking ? seekProgress * duration : min(duration, lyricsService.estimatedPosition)
            let fraction = min(1, max(0, position / duration))
            let barHeight: CGFloat = (isHoveringProgress || isSeeking) ? 10 : 6

            // Tiempos en la misma línea que la barra (transcurrido · barra · restante)
            HStack(spacing: 12) {
                Text(formatTime(position))
                    .frame(width: 42, alignment: .leading)
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.white.opacity(0.22))
                        Capsule()
                            .fill(Color.white.opacity((isHoveringProgress || isSeeking) ? 1 : 0.85))
                            .frame(width: max(barHeight, geo.size.width * fraction))
                    }
                    .frame(height: barHeight)
                    .frame(maxHeight: .infinity, alignment: .center)
                    .contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { value in
                                isSeeking = true
                                seekProgress = min(1, max(0, Double(value.location.x / geo.size.width)))
                            }
                            .onEnded { value in
                                let target = min(1, max(0, Double(value.location.x / geo.size.width))) * duration
                                musicService.seek(to: target)
                                isSeeking = false
                            }
                    )
                }
                .frame(height: 16)
                .onHover { hovering in
                    withAnimation(.spring(response: 0.25, dampingFraction: 0.8)) { isHoveringProgress = hovering }
                }
                .animation(.spring(response: 0.25, dampingFraction: 0.8), value: isSeeking)

                Text("-" + formatTime(max(0, duration - position)))
                    .frame(width: 46, alignment: .trailing)
            }
            .font(.system(size: 12, weight: .medium))
            .monospacedDigit()
            .foregroundStyle(.white.opacity(0.55))
        }
    }

    /// Transporte centrado (anterior · reproducir/pausa · siguiente) y la salida de audio discreta a la derecha
    private var transportControls: some View {
        ZStack {
            HStack(spacing: 40) {
                Button {
                    previousTick += 1
                    musicService.previousTrack()
                    appState.hapticService.triggerSnap()
                } label: {
                    Image(systemName: "backward.fill")
                        .font(.system(size: 26, weight: .regular))
                        .symbolEffect(.bounce.down, value: previousTick)
                }
                .buttonStyle(TransportButtonStyle(diameter: 54))

                Button {
                    musicService.togglePlayPause()
                    appState.hapticService.triggerExpand()
                } label: {
                    Image(systemName: track.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 34, weight: .regular))
                        .contentTransition(.symbolEffect(.replace.downUp))
                        .frame(width: 40, height: 40)
                }
                .buttonStyle(TransportButtonStyle(diameter: 64))

                Button {
                    nextTick += 1
                    musicService.nextTrack()
                    appState.hapticService.triggerSnap()
                } label: {
                    Image(systemName: "forward.fill")
                        .font(.system(size: 26, weight: .regular))
                        .symbolEffect(.bounce.down, value: nextTick)
                }
                .buttonStyle(TransportButtonStyle(diameter: 54))
            }

            if let showRoutes = onShowRoutes {
                HStack {
                    Spacer()
                    Button(action: showRoutes) {
                        Image(systemName: audioService.isAirPodsActive ? audioService.currentDeviceIcon : "laptopcomputer")
                            .font(.system(size: 17, weight: .regular))
                            .foregroundStyle(audioService.isAirPodsActive ? AnyShapeStyle(Color.blue) : AnyShapeStyle(.white.opacity(0.7)))
                    }
                    .buttonStyle(TransportButtonStyle(diameter: 40))
                    .help("Salida de audio: \(audioService.currentDeviceName)")
                }
            }
        }
        .foregroundStyle(.white)
    }

    // MARK: - Columna de letras

    @ViewBuilder
    private var lyricsColumn: some View {
        if lyricsService.isLoading {
            ProgressView()
                .controlSize(.regular)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if lyricsService.hasSyncedLyrics {
            SyncedLyricsView(lyrics: lyricsService, isPlaying: track.isPlaying)
        } else {
            unsyncedLyrics
        }
    }

    /// Letra sin tiempos: se muestra completa y fija, sin fingir sincronía
    private var unsyncedLyrics: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 18) {
                Text("Letra sin sincronizar")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.45))
                    .padding(.top, 60)
                ForEach(lyricsService.lines) { line in
                    Text(line.text)
                        .font(.system(size: 24, weight: .bold))
                        .foregroundStyle(.white.opacity(0.78))
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 120)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .mask(LyricsFadeMask())
    }

    // MARK: - Botones de la esquina

    private var cornerButtons: some View {
        HStack(spacing: 10) {
            cornerButton("quote.bubble", isOn: showsLyrics,
                         help: !hasLyrics ? L("Esta canción no tiene letra") : (appState.showsBigLyrics ? L("Quitar la letra") : L("Mostrar la letra"))) {
                appState.showsBigLyrics.toggle()
            }
            .disabled(!hasLyrics)
            .opacity(hasLyrics ? 1 : 0.4)
            if LivingCoverView.isAvailable {
                cornerButton("photo", isOn: appState.usesLivingCover,
                             help: appState.usesLivingCover ? L("Portada normal") : L("Portada en movimiento a toda la pantalla")) {
                    appState.usesLivingCover.toggle()
                }
            }
            cornerButton("xmark", isOn: false, help: L("Cerrar")) {
                SoundFeedbackService.shared.playActionDismissed()
                if let dismiss = onDismiss {
                    dismiss()
                } else {
                    withAnimation(.spring(response: 0.42, dampingFraction: 0.85)) {
                        appState.lockScreenStyle = .heroWidget
                        appState.isAmbientCanvasOpen = false
                    }
                }
            }
        }
        .padding(22)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
    }

    /// Prendido: relleno, como los botones de letra y de salida de audio de Apple Music
    private func cornerButton(_ symbol: String, isOn: Bool, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: isOn ? "\(symbol).fill" : symbol)
                .font(.system(size: 13, weight: .bold))
                .contentTransition(.symbolEffect(.replace))
                .foregroundStyle(isOn ? Color.black.opacity(0.8) : .white.opacity(0.75))
                .frame(width: 32, height: 32)
                .background(Circle().fill(Color.white.opacity(isOn ? 0.85 : 0.14)))
                .frame(width: 40, height: 40)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityLabel(help)
        .animation(.easeOut(duration: 0.2), value: isOn)
    }

    private func formatTime(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "0:00" }
        let s = Int(seconds)
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}

// MARK: - Botones de transporte

/// Estado de presión al estilo iOS: el símbolo se encoge y aparece un círculo de resalte detrás.
struct TransportButtonStyle: ButtonStyle {
    let diameter: CGFloat
    @State private var isHovering = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.84 : 1)
            .frame(width: diameter, height: diameter)
            .background(
                Circle()
                    .fill(Color.white.opacity(configuration.isPressed ? 0.16 : (isHovering ? 0.07 : 0)))
                    .scaleEffect(configuration.isPressed ? 1 : 0.82)
            )
            .contentShape(Circle())
            .animation(.spring(response: 0.28, dampingFraction: 0.62), value: configuration.isPressed)
            .animation(.easeOut(duration: 0.18), value: isHovering)
            .onHover { isHovering = $0 }
    }
}

// MARK: - Fondo

/// Degradado de los colores de la carátula que se mueve lentamente, oscurecido para que el texto se lea.
private struct AmbientArtworkBackground: View {
    let primary: Color
    let secondary: Color
    var isOLED: Bool = false
    @State private var drift = false

    var body: some View {
        ZStack {
            // Los colores de la carátula se conservan en todos los modos (como en el iPhone); en OLED el fondo
            // base es negro puro y el velo es más profundo
            (isOLED ? Color.black : Color(red: 0.04, green: 0.04, blue: 0.06))
            if #available(macOS 15.0, *) {
                // Rendimiento: la malla se dibuja UNA vez y lo que se mueve es la capa (escala, giro y desplazamiento
                // con animaciones de Core Animation a la frecuencia de la pantalla). Antes se recalculaba la malla
                // a pantalla completa 30 veces por segundo y todo se veía a ≤30 fps.
                MeshGradient(
                    width: 3,
                    height: 3,
                    points: [
                        [0, 0], [0.5, 0], [1, 0],
                        [0, 0.55], [0.42, 0.48], [1, 0.45],
                        [0, 1], [0.6, 1], [1, 1]
                    ],
                    colors: [
                        primary, primary.opacity(0.85), secondary,
                        secondary.opacity(0.9), primary.opacity(0.75), secondary.opacity(0.8),
                        primary.opacity(0.7), secondary, primary.opacity(0.9)
                    ]
                )
                .scaleEffect(drift ? 1.45 : 1.30)
                .rotationEffect(.degrees(drift ? 14 : -10))
                .offset(x: drift ? 60 : -50, y: drift ? -36 : 30)
                .animation(.easeInOut(duration: 18).repeatForever(autoreverses: true), value: drift)
                .opacity(0.85)
                .onAppear { drift = true }
            } else {
                LinearGradient(colors: [primary, secondary], startPoint: .topLeading, endPoint: .bottomTrailing)
                    .opacity(0.8)
            }
            Color.black.opacity(isOLED ? 0.52 : 0.38)
        }
        // La malla escalada no debe salirse del marco (durante la transformación desde la tarjeta)
        .clipped()
        .ignoresSafeArea()
        .animation(.easeInOut(duration: 1.2), value: primary)
    }
}

// MARK: - Transformación compartida con el reproductor compacto

extension View {
    /// `matchedGeometryEffect` sólo cuando hay espacio de nombres (en la ventana de escritorio no lo hay)
    @ViewBuilder
    func lockMatched(_ id: String, _ namespace: Namespace.ID?) -> some View {
        if let namespace = namespace {
            matchedGeometryEffect(id: id, in: namespace)
        } else {
            self
        }
    }
}
