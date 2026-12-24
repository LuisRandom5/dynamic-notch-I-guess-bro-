import Foundation

/// ¿Usar las animaciones oficiales de los AirPods? Son de Apple: ni la app ni el repositorio las traen, y cada persona
/// decide si su Mac las descarga de los servidores de Apple. Sin eso se muestra el ícono de su modelo.
public final class AirPodsOfficialArt: ObservableObject {
    public static let shared = AirPodsOfficialArt()

    public enum Choice: String {
        /// Aún no se le ha preguntado (o no contestó)
        case unasked
        case allowed, declined
    }
    public enum Download: Equatable { case idle, running, failed }

    private static let key = "airPodsOfficialArt"
    private static let asksKey = "airPodsOfficialArtAsks"
    /// La isla pregunta sola pocas veces; después queda en Ajustes y al tocar la isla
    static let maxAutomaticAsks = 2

    @Published public private(set) var choice: Choice
    @Published public private(set) var download: Download = .idle
    /// Cambia al terminar una descarga: las vistas vuelven a buscar los archivos
    @Published public private(set) var revision = 0

    /// Se puede leer desde cualquier hilo
    static var isAllowed: Bool { !isPreviewing && UserDefaults.standard.string(forKey: key) == Choice.allowed.rawValue }
    /// Sólo diagnóstico (debugPreview)
    private static var isPreviewing = false

    private init() {
        let choice = Self.initialChoice(saved: UserDefaults.standard.string(forKey: Self.key),
                                        hasDownloads: AirPodsAssetService.hasDownloads)
        self.choice = choice
        if choice != .unasked { UserDefaults.standard.set(choice.rawValue, forKey: Self.key) }
    }

    /// Quien ya las tenía descargadas de antes las sigue viendo sin que se le pregunte
    static func initialChoice(saved: String?, hasDownloads: Bool) -> Choice {
        saved.flatMap(Choice.init(rawValue:)) ?? (hasDownloads ? .allowed : .unasked)
    }

    public func allow(for identity: AirPodsAssetService.Identity? = AirPodsAssetService.currentIdentity) {
        save(.allowed)
        AirPodsAssetService.shared.prefetch(identity)
    }

    public func decline() { save(.declined) }

    /// Apagarlo en Ajustes también borra lo descargado
    public func setEnabled(_ enabled: Bool) {
        if enabled {
            allow()
        } else {
            decline()
            AirPodsAssetService.shared.removeDownloads()
        }
    }

    /// ¿Toca preguntar al conectar estos AirPods? Cuenta la pregunta.
    func shouldAsk(for identity: AirPodsAssetService.Identity?) -> Bool {
        guard choice == .unasked, identity != nil else { return false }
        if Self.isPreviewing { return true }
        let asks = UserDefaults.standard.integer(forKey: Self.asksKey)
        guard asks < Self.maxAutomaticAsks else { return false }
        UserDefaults.standard.set(asks + 1, forKey: Self.asksKey)
        return true
    }

    /// Lo llama la descarga, desde cualquier hilo
    func report(_ state: Download) {
        DispatchQueue.main.async {
            self.download = state
            if state == .idle { self.revision += 1 }
        }
    }

    private func save(_ new: Choice) {
        UserDefaults.standard.set(new.rawValue, forKey: Self.key)
        Self.isPreviewing = false
        choice = new
        download = .idle
    }

    #if !BETA
    /// Diagnóstico (POST /debug/airpods-art): ver la pregunta como alguien nuevo, sin borrar nada. nil regresa a lo guardado
    func debugPreview(_ preview: Choice?) {
        Self.isPreviewing = preview != nil
        choice = preview ?? Self.initialChoice(saved: UserDefaults.standard.string(forKey: Self.key), hasDownloads: AirPodsAssetService.hasDownloads)
    }
    #endif
}
