import Foundation

/// Volumen de Spotify en el aparato donde suena (la consola, la tele…). Con la música fuera de esta Mac, el volumen del
/// sistema no la mueve; Spotify acepta el cambio por AppleScript y se lo pasa al aparato.
final class SpotifyVolume: ObservableObject {
    static let shared = SpotifyVolume()

    /// 0…1; nil hasta leerlo la primera vez
    @Published private(set) var level: Float?

    /// AppleScript espera la respuesta de Spotify: nunca en el hilo principal
    private let queue = DispatchQueue(label: "com.luisrandom.DynamicNotch.SpotifyVolume", qos: .userInitiated)
    /// Al arrastrar llegan decenas de valores por segundo: sólo se manda el último
    private var pending: Int?
    private var isSending = false
    private var lastChange = Date.distantPast

    private init() {}

    func refresh() {
        queue.async { [weak self] in
            guard let value = Self.run("return sound volume")?.int32Value else { return }
            DispatchQueue.main.async {
                // Una lectura vieja no pisa lo que se acaba de mover
                guard let self, Date().timeIntervalSince(self.lastChange) > 2 else { return }
                self.level = Float(min(100, max(0, value))) / 100
            }
        }
    }

    func set(_ value: Float) {
        let clamped = min(1, max(0, value))
        level = clamped
        lastChange = Date()
        pending = Int((clamped * 100).rounded())
        sendNext()
    }

    private func sendNext() {
        guard !isSending, let value = pending else { return }
        pending = nil
        isSending = true
        queue.async { [weak self] in
            _ = Self.run("set sound volume to \(value)")
            // Spotify lo manda por internet al aparato: más seguido se acumula y llega tarde
            Thread.sleep(forTimeInterval: 0.12)
            DispatchQueue.main.async {
                self?.isSending = false
                self?.sendNext()
            }
        }
    }

    private static func run(_ command: String) -> NSAppleEventDescriptor? {
        let source = """
        if application id "com.spotify.client" is running then
            tell application id "com.spotify.client"
                \(command)
            end tell
        end if
        """
        var error: NSDictionary?
        let result = NSAppleScript(source: source)?.executeAndReturnError(&error)
        if let error { DNDLogger.log("SpotifyVolume: \(error[NSAppleScript.errorMessage] ?? "error")") }
        return error == nil ? result : nil
    }
}
