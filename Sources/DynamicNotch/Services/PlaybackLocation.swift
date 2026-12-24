import Combine
import Foundation
import Network

/// Un aparato de la red donde puede sonar Spotify (Spotify Connect)
struct SpotifyDevice: Equatable, Identifiable {
    let id: String
    let name: String
    let type: String
    /// Alguien lo está usando con Spotify. No dice quién: puede ser otra persona de la casa
    let isBusy: Bool

    /// Mismo dibujo que usa Spotify para cada tipo de aparato
    var icon: String { Self.icon(forType: type) }

    static func icon(forType type: String) -> String {
        switch type.uppercased() {
        case "GAMECONSOLE", "GAME_CONSOLE": return "gamecontroller.fill"
        case "TV": return "tv.fill"
        case "STB", "CASTVIDEO", "CAST_VIDEO": return "tv.and.mediabox.fill"
        case "AVR": return "hifireceiver.fill"
        case "SMARTPHONE": return "iphone"
        case "TABLET": return "ipad"
        case "COMPUTER": return "laptopcomputer"
        case "AUTOMOBILE": return "car.fill"
        default: return "hifispeaker.fill"
        }
    }

    /// Respuesta de `getInfo`. Viene de la red: el nombre se limpia y se recorta antes de mostrarlo.
    init?(info: [String: Any]) {
        guard let id = info["deviceID"] as? String, !id.isEmpty else { return nil }
        let candidates = [info["remoteName"], info["modelDisplayName"], info["brandDisplayName"]]
        let name = candidates.compactMap { $0 as? String }
            .map { raw in
                String(raw.replacingOccurrences(of: "_", with: " ")
                    .components(separatedBy: .controlCharacters).joined()
                    .trimmingCharacters(in: .whitespaces).prefix(40))
            }
            .first { !$0.isEmpty }
        guard let name else { return nil }
        self.init(id: id, name: name, type: info["deviceType"] as? String ?? "",
                  isBusy: (info["availability"] as? String)?.uppercased() == "BUSY")
    }

    init(id: String, name: String, type: String, isBusy: Bool) {
        self.id = id
        self.name = name
        self.type = type
        self.isBusy = isBusy
    }
}

/// Dónde suena la música: en esta Mac o en otro aparato y, si se puede saber, en cuál.
///
/// Spotify no se lo dice a otras apps, pero cada aparato de la casa cuenta por la red si está ocupado. Con uno solo
/// no hay duda. Con varios no se adivina: se descartan los que seguían ocupados cuando la música sonaba aquí y, si aún
/// quedan varios, la persona elige y se recuerda. Un iPhone u otra computadora no se anuncian: "Otro aparato".
final class PlaybackLocation: ObservableObject {
    static let shared = PlaybackLocation()

    @Published private(set) var isElsewhere = false
    /// nil: suena en otro lado, pero no se sabe en cuál
    @Published private(set) var device: SpotifyDevice?
    /// Entre cuáles elegir
    @Published private(set) var options: [SpotifyDevice] = []

    private static let busyAtHomeKey = "spotifyBusyWhilePlayingHere"
    private static let chosenKey = "spotifyChosenDevice"
    static let lookupKey = "spotifyDeviceLookupEnabled"

    private var isSpotify = false
    private var lastScan = Date.distantPast
    private var isScanning = false
    private var emptyScans = 0
    private var finder: SpotifyDeviceFinder?

    private init() {}

    /// Lo llama AudioSpectrumEngine (hilo principal) cuando la música se va a otro aparato o regresa
    func update(isElsewhere: Bool, source: String) {
        guard isElsewhere != self.isElsewhere else { return }
        self.isElsewhere = isElsewhere
        isSpotify = source == "Spotify"
        device = nil
        options = []
        lastScan = .distantPast
        emptyScans = 0
        if isElsewhere {
            refresh()
        } else if isSpotify {
            // Los que sigan ocupados con la música ya aquí son de alguien más. Con margen, para que el que se acaba
            // de soltar deje de estarlo
            DispatchQueue.main.asyncAfter(deadline: .now() + 8) { [weak self] in
                guard let self, !self.isElsewhere, MusicService.shared.currentTrack.isPlaying else { return }
                self.scan { found in
                    guard !self.isElsewhere else { return }
                    UserDefaults.standard.set(found.filter(\.isBusy).map(\.id), forKey: Self.busyAtHomeKey)
                }
            }
        }
    }

    /// Vuelve a preguntar (p. ej. al abrir la isla): la música pudo pasar de la consola a la tele
    func refresh() {
        guard isElsewhere, isSpotify, Date().timeIntervalSince(lastScan) > 15 else { return }
        lastScan = Date()
        scan { [weak self] found in
            guard let self, self.isElsewhere else { return }
            if found.isEmpty, self.emptyScans < 3 {
                // Recién abierta (o actualizada) la app, macOS tarda unos segundos en dejarla ver la red local
                self.emptyScans += 1
                self.lastScan = .distantPast
                DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self] in self?.refresh() }
                return
            }
            let busy = found.filter(\.isBusy)
            let picked = Self.pick(busy: busy, busyAtHome: Set(UserDefaults.standard.stringArray(forKey: Self.busyAtHomeKey) ?? []),
                                   chosenId: UserDefaults.standard.string(forKey: Self.chosenKey))
            if self.options != busy { self.options = busy }
            if self.device != picked { self.device = picked }
        }
    }

    func choose(_ device: SpotifyDevice) {
        UserDefaults.standard.set(device.id, forKey: Self.chosenKey)
        self.device = device
    }

    /// Pura, para poder probarla
    static func pick(busy: [SpotifyDevice], busyAtHome: Set<String>, chosenId: String?) -> SpotifyDevice? {
        if let chosen = busy.first(where: { $0.id == chosenId }) { return chosen }
        let rest = busy.filter { !busyAtHome.contains($0.id) }
        return rest.count == 1 ? rest[0] : nil
    }

    private func scan(_ completion: @escaping ([SpotifyDevice]) -> Void) {
        guard UserDefaults.standard.object(forKey: Self.lookupKey) as? Bool ?? true, !isScanning else { return }
        isScanning = true
        let finder = SpotifyDeviceFinder()
        self.finder = finder
        finder.find { [weak self] found in
            self?.isScanning = false
            self?.finder = nil
            DNDLogger.log("PlaybackLocation: \(found.count) aparatos con Spotify, \(found.filter(\.isBusy).count) ocupados")
            completion(found)
        }
    }
}

/// Busca los aparatos con Spotify Connect de la red y les pregunta su nombre, su tipo y si están ocupados
/// (petición `getInfo`, sólo lectura, sin cuenta ni contraseña). Todo en el hilo principal.
private final class SpotifyDeviceFinder {
    private static let browseTime: TimeInterval = 3
    private static let maxResponse = 64 * 1024

    private var browser: NWBrowser?
    private var asked: Set<NWEndpoint> = []
    private var connections: [NWConnection] = []
    private var found: [SpotifyDevice] = []

    func find(_ completion: @escaping ([SpotifyDevice]) -> Void) {
        let browser = NWBrowser(for: .bonjourWithTXTRecord(type: "_spotify-connect._tcp", domain: nil), using: .tcp)
        self.browser = browser
        browser.browseResultsChangedHandler = { [weak self] results, _ in
            for result in results { self?.ask(result) }
        }
        browser.start(queue: .main)
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.browseTime) { [self] in
            browser.cancel()
            connections.forEach { $0.cancel() }
            connections = []
            completion(found.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending })
        }
    }

    private func ask(_ result: NWBrowser.Result) {
        guard asked.count < 24, asked.insert(result.endpoint).inserted else { return }
        var path = "/"
        if case .bonjour(let record) = result.metadata, let cpath = record["CPath"], cpath.hasPrefix("/"),
           cpath.allSatisfy({ $0.isASCII && !$0.isWhitespace && !$0.isNewline }) {
            path = cpath
        }
        let connection = NWConnection(to: result.endpoint, using: .tcp)
        connections.append(connection)
        connection.stateUpdateHandler = { [weak self] state in
            guard case .ready = state else { return }
            let request = "GET \(path)?action=getInfo HTTP/1.1\r\nHost: spotify-connect.local\r\nConnection: close\r\n\r\n"
            connection.send(content: Data(request.utf8), completion: .contentProcessed { _ in })
            self?.receive(on: connection, buffer: Data())
        }
        connection.start(queue: .main)
    }

    private func receive(on connection: NWConnection, buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 16 * 1024) { [weak self] data, _, isComplete, error in
            guard let self else { return }
            let buffer = buffer + (data ?? Data())
            if let device = Self.parse(buffer) {
                if !self.found.contains(where: { $0.id == device.id }) { self.found.append(device) }
                connection.cancel()
            } else if !isComplete, error == nil, buffer.count < Self.maxResponse {
                self.receive(on: connection, buffer: buffer)
            } else {
                connection.cancel()
            }
        }
    }

    /// nil mientras la respuesta no esté completa
    static func parse(_ response: Data) -> SpotifyDevice? {
        guard let start = response.firstIndex(of: UInt8(ascii: "{")), let end = response.lastIndex(of: UInt8(ascii: "}")), start < end,
              let info = try? JSONSerialization.jsonObject(with: response[start...end]) as? [String: Any] else { return nil }
        return SpotifyDevice(info: info)
    }
}
