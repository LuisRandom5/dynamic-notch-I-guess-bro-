import AppKit

/// Que la isla de verdad esté en pantalla. Su ventana va en todos los escritorios, pero macOS a veces la deja amarrada a
/// uno solo (pasó al salir de un video a pantalla completa): la app seguía recibiendo los gestos y no se veía nada.
/// Se mira al cambiar de escritorio, al despertar y cada tanto; si falta, se regresa.
final class IslandPresence {
    static let shared = IslandPresence()

    enum Remedy: Equatable { case nothing, reassert, rebuild }

    private var timer: PacedTimer?
    private var misses = 0
    private var checkId = 0

    private init() {}

    func start() {
        guard timer == nil else { return }
        timer = PacedTimer(every: 10, saving: 20) { [weak self] in self?.check() }
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.activeSpaceDidChangeNotification, NSWorkspace.screensDidWakeNotification, NSWorkspace.didWakeNotification] {
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in self?.check(after: 1) }
        }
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
