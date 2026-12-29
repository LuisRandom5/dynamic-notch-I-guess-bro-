import AppKit
import Combine

/// Que la isla de verdad esté en pantalla. Su ventana va en todos los escritorios, pero macOS a veces la deja amarrada a
/// uno solo (pasó al salir de un video a pantalla completa): la app seguía recibiendo los gestos y no se veía nada.
/// Pasa sobre todo tras dormir o bloquear la Mac, y no se nota hasta cambiar de escritorio: la isla abierta se quedaba atrás
/// unos segundos. Por eso no basta ver si está en pantalla: se revisa si sigue en TODOS los escritorios al despertar, al
/// abrirla y al empezar a deslizar, y se arregla ahí, antes de que falte.
final class IslandPresence {
    static let shared = IslandPresence()

    enum Remedy: Equatable { case nothing, reassert, rebuild }

    private var timer: PacedTimer?
    private var misses = 0
    private var checkId = 0

    private init() {}

    func start() {
        guard timer == nil else { return }
        timer = PacedTimer(every: 30, saving: 60) { [weak self] in self?.check() }
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.activeSpaceDidChangeNotification, NSWorkspace.screensDidWakeNotification, NSWorkspace.didWakeNotification] {
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in self?.check(after: 1) }
        }
        // Al desbloquear: macOS todavía está acomodando ventanas
        NotificationCenter.default.addObserver(forName: SystemIdleState.didChange, object: nil, queue: .main) { [weak self] _ in
            for delay in [0.6, 3] { DispatchQueue.main.asyncAfter(deadline: .now() + delay) { self?.ensureEverywhere("al desbloquear") } }
        }
        openingObserver = AppState.shared.$mode.removeDuplicates().filter { $0 == .expanded || $0 == .shelf }
            .sink { [weak self] _ in DispatchQueue.main.async { self?.ensureEverywhere("al abrirla") } }
    }
    private var openingObserver: AnyCancellable?

    /// Si quedó amarrada a unos escritorios nada más, ventana nueva ya. Con el mismo contenido: no se nota.
    func ensureEverywhere(_ moment: String) {
        let manager = NotchWindowManager.shared
        guard let panel = manager.panel, !manager.isHiddenForFullScreen, !SystemIdleState.isScreenUnavailable,
              let displays = Spaces.userSpacesByDisplay(), let current = Spaces.spaces(of: panel),
              Self.isMissingSpaces(window: current, displays: displays) else { return }
        DNDLogger.log("IslandPresence: \(moment), sólo estaba en \(current.count) de \(displays.map(\.count).max() ?? 0) escritorios → ventana nueva")
        manager.replacePanel()
    }

    /// Recién llegado a otro escritorio, antes de volver a enseñarla
    func ensureHere() {
        let manager = NotchWindowManager.shared
        guard let panel = manager.panel, !manager.isHiddenForFullScreen, !SystemIdleState.isScreenUnavailable, !Self.isOnScreen(panel) else { return }
        DNDLogger.log("IslandPresence: no llegó a este escritorio → ventana nueva")
        manager.replacePanel()
    }

    /// `displays`: los escritorios normales de cada pantalla. Los de pantalla completa no cuentan (ahí a veces no va)
    static func isMissingSpaces(window: [Int], displays: [[Int]]) -> Bool {
        let window = Set(window)
        // La pantalla donde está; si no está en ninguna, le faltan todos
        guard let home = displays.first(where: { !window.isDisjoint(with: $0) }) else { return displays.contains { !$0.isEmpty } }
        return !Set(home).isSubset(of: window)
    }

    /// Con un momento de espera: durante el cambio de escritorio o el desvanecido la ventana entra y sale
    func check(after delay: TimeInterval) {
        checkId += 1
        let id = checkId
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self, id == self.checkId else { return }
            self.check()
        }
    }

    private func check() {
        let manager = NotchWindowManager.shared
        guard let panel = manager.panel, !manager.isHiddenForFullScreen, !SystemIdleState.isScreenUnavailable else {
            misses = 0
            return
        }
        // Por si se quedó en un monitor que ya no está: macOS la da por visible aunque nadie la vea
        manager.repositionWindow()
        guard !Self.isOnScreen(panel) else {
            if misses > 0 { DNDLogger.log("IslandPresence: la isla ya está en pantalla") }
            misses = 0
            return
        }
        misses += 1
        switch Self.remedy(misses: misses) {
        case .nothing: break
        case .reassert:
            DNDLogger.log("IslandPresence: la isla no está en este escritorio → se vuelve a poner en todos")
            manager.reassertPanel()
        case .rebuild:
            DNDLogger.log("IslandPresence: sigue sin verse → ventana nueva (intento \(misses))")
            manager.replacePanel()
        }
        // Luego de varios intentos se deja al sondeo normal
        if misses < 6 { check(after: 0.6) }
    }

    /// La primera falta puede ser un cambio a medias; después lo barato, y si no basta, otra ventana
    static func remedy(misses: Int) -> Remedy {
        switch misses {
        case ...1: return .nothing
        case 2: return .reassert
        default: return .rebuild
        }
    }

    /// Lo que dice macOS, no la app: `isVisible` seguía en verdadero con la isla perdida
    static func isOnScreen(_ window: NSWindow) -> Bool {
        guard window.windowNumber > 0 else { return false }
        let info = CGWindowListCopyWindowInfo(.optionIncludingWindow, CGWindowID(window.windowNumber)) as? [[String: Any]]
        return info?.first?[kCGWindowIsOnscreen as String] as? Bool ?? false
    }
}

extension IslandPresence {
    /// La amarra a otro escritorio en el servidor de ventanas sin que AppKit se entere: `orderFront` no la trae de vuelta,
    /// igual que cuando le pasó a macOS
    func loseForDiagnostics(space: Int) -> Bool {
        guard BuildFlavor.hasDeveloperTools, let panel = NotchWindowManager.shared.panel,
              let handle = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_NOW),
              let connection = dlsym(handle, "SLSMainConnectionID"),
              let move = dlsym(handle, "SLSSpaceAddWindowsAndRemoveFromSpaces") else { return false }
        typealias Connection = @convention(c) () -> Int32
        typealias Move = @convention(c) (Int32, UInt64, CFArray, Int32) -> Int32
        let id = unsafeBitCast(connection, to: Connection.self)()
        _ = unsafeBitCast(move, to: Move.self)(id, UInt64(space), [panel.windowNumber] as CFArray, 7)
        return !Self.isOnScreen(panel)
    }
}

/// En qué escritorios está cada ventana. macOS no lo dice con funciones públicas; si algún día faltan éstas, no se revisa y
/// queda la otra comprobación (que esté en pantalla).
enum Spaces {
    private typealias Connection = @convention(c) () -> Int32
    private typealias CopySpaces = @convention(c) (Int32, Int32, CFArray) -> Unmanaged<CFArray>?
    private typealias CopyDisplays = @convention(c) (Int32) -> Unmanaged<CFArray>?

    private static let library = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_NOW)
    private static func function<T>(_ name: String, as type: T.Type) -> T? {
        library.flatMap { dlsym($0, name) }.map { unsafeBitCast($0, to: type) }
    }
    private static let connection = function("SLSMainConnectionID", as: Connection.self)?()
    private static let copySpaces = function("SLSCopySpacesForWindows", as: CopySpaces.self)
    private static let copyDisplays = function("SLSCopyManagedDisplaySpaces", as: CopyDisplays.self)

    static func spaces(of window: NSWindow) -> [Int]? {
        guard let connection, let copySpaces, window.windowNumber > 0 else { return nil }
        return copySpaces(connection, 7, [window.windowNumber] as CFArray)?.takeRetainedValue() as? [Int]
    }

    /// El escritorio que se ve en la pantalla de la isla es de una app a pantalla completa (tipo 4)
    static var isFullScreen: Bool { isFullScreen(ScreenService.shared.targetScreen ?? NSScreen.main) }

    static func isFullScreen(_ screen: NSScreen?) -> Bool {
        guard let connection, let copyDisplays,
              let displays = copyDisplays(connection)?.takeRetainedValue() as? [[String: Any]] else { return false }
        let number = screen?.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
        let id = number.flatMap { CGDisplayCreateUUIDFromDisplayID($0)?.takeRetainedValue() }.map { CFUUIDCreateString(nil, $0) as String }
        // Con un solo grupo de escritorios para todas las pantallas, macOS lo llama "Main"
        let display = displays.first { $0["Display Identifier"] as? String == id } ?? (displays.count == 1 ? displays[0] : nil)
        return ((display?["Current Space"] as? [String: Any])?["type"] as? Int) == 4
    }

    static func userSpacesByDisplay() -> [[Int]]? {
        guard let connection, let copyDisplays,
              let displays = copyDisplays(connection)?.takeRetainedValue() as? [[String: Any]] else { return nil }
        return displays.map { display in
            ((display["Spaces"] as? [[String: Any]]) ?? []).filter { ($0["type"] as? Int) == 0 }.compactMap { $0["ManagedSpaceID"] as? Int }
        }
    }
}
