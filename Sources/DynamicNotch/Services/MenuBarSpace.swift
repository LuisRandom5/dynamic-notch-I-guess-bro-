import AppKit
import ApplicationServices
import Combine

/// Cuánto lugar dejan los menús de la app activa (Archivo, Edición…) a cada lado de la isla. Con muchos menús llegan
/// hasta el notch, y las alas y las bolitas los tapaban y se quedaban con sus clics.
///
/// Se leen por accesibilidad (sólo la posición de los menús) al cambiar de app y, por si la app cambia los suyos, cada
/// tanto mientras la isla muestra algo. Sin permiso de accesibilidad se supone que hay lugar.
final class MenuBarSpace: ObservableObject {
    static let shared = MenuBarSpace()

    /// Puntos libres junto al notch (o la cápsula en reposo)
    struct Free: Equatable {
        var left: CGFloat = .infinity
        var right: CGFloat = .infinity
    }

    /// Qué lados puede usar la música
    enum Wings { case both, leftOnly, rightOnly, none }

    @Published private(set) var free = Free()

    /// Aire entre el último menú y la isla
    static let margin: CGFloat = 4

    private let queue = DispatchQueue(label: "com.luisrandom.DynamicNotch.MenuBarSpace", qos: .userInitiated)
    private var cancellables: Set<AnyCancellable> = []
    private var timer: PacedTimer?

    private init() {}

    func start() {
        guard timer == nil else { return }
        NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didActivateApplicationNotification)
            .sink { [weak self] _ in
                // La barra tarda un instante en cambiar, y algunas apps agregan menús poco después de abrir
                for delay in [0.12, 0.9] { DispatchQueue.main.asyncAfter(deadline: .now() + delay) { self?.refresh() } }
            }
            .store(in: &cancellables)
        ScreenService.shared.$currentGeometry.removeDuplicates().dropFirst()
            .sink { [weak self] _ in DispatchQueue.main.async { self?.refresh() } }
            .store(in: &cancellables)
        AppState.shared.$yieldsToMenus.removeDuplicates().dropFirst()
            .sink { [weak self] _ in DispatchQueue.main.async { self?.refresh() } }
            .store(in: &cancellables)
        timer = PacedTimer(every: 8, saving: 30) { [weak self] in
            guard AppState.shared.mode != .idle || !ActivityCenter.shared.activeActivities.isEmpty else { return }
            self?.refresh()
        }
        refresh()
    }

    func refresh() {
        guard AppState.shared.yieldsToMenus else { return publish(Free()) }
        guard !SystemIdleState.isScreenUnavailable, let app = NSWorkspace.shared.menuBarOwningApplication else { return }
        let geometry = ScreenService.shared.currentGeometry
        let screens = NSScreen.screens.map(\.frame)
        let pid = app.processIdentifier
        queue.async { [weak self] in
            guard let items = Self.menuFrames(pid: pid) else { return }
            // La barra se repite en cada pantalla: cuenta la posición dentro de la suya
            let relative = items.map { item -> CGRect in
                let screen = screens.first { $0.minX <= item.midX && item.midX < $0.maxX }
                return item.offsetBy(dx: -(screen?.minX ?? 0), dy: 0)
            }
            let rest = geometry.notchBoundsInScreen.offsetBy(dx: -geometry.screenBounds.minX, dy: 0)
            let free = Self.free(menus: relative, island: rest)
            DispatchQueue.main.async { self?.publish(free) }
        }
    }

    private func publish(_ value: Free) {
        guard value != free else { return }
        free = value
        DNDLogger.log("MenuBarSpace: libre a la izquierda \(value.left), a la derecha \(value.right)")
        // Con la isla ya acomodada: las bolitas cambian de lado y la zona de clic se recorta
        DispatchQueue.main.async {
            ActivityCenter.shared.recalculateRoles()
            NotchWindowManager.shared.updateHitAreaForCurrentState()
        }
    }

    // MARK: - Reglas (puras)

    static func free(menus: [CGRect], island: CGRect) -> Free {
        var result = Free()
        for menu in menus where menu.width > 1 {
            if menu.midX < island.midX {
                result.left = min(result.left, max(0, island.minX - menu.maxX))
            } else {
                result.right = min(result.right, max(0, menu.minX - island.maxX))
            }
        }
        return result
    }

    static func wings(_ free: Free, wingWidth: CGFloat) -> Wings {
        let left = free.left >= wingWidth + margin, right = free.right >= wingWidth + margin
        switch (left, right) {
        case (true, true): return .both
        case (true, false): return .leftOnly
        case (false, true): return .rightOnly
        case (false, false): return .none
        }
    }

    // MARK: - Accesibilidad

    private static func menuFrames(pid: pid_t) -> [CGRect]? {
        let app = AXUIElementCreateApplication(pid)
        // Una app trabada no detiene nada: se queda lo último que se supo
        AXUIElementSetMessagingTimeout(app, 0.4)
        guard let bar = attribute(app, kAXMenuBarAttribute), CFGetTypeID(bar) == AXUIElementGetTypeID(),
              let menus = attribute(bar as! AXUIElement, kAXChildrenAttribute) as? [AXUIElement] else { return nil }
        return menus.compactMap(frame)
    }

    private static func attribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success ? value : nil
    }

    private static func frame(_ element: AXUIElement) -> CGRect? {
        guard let position = attribute(element, kAXPositionAttribute), CFGetTypeID(position) == AXValueGetTypeID(),
              let size = attribute(element, kAXSizeAttribute), CFGetTypeID(size) == AXValueGetTypeID() else { return nil }
        var origin = CGPoint.zero, extent = CGSize.zero
        guard AXValueGetValue(position as! AXValue, .cgPoint, &origin), AXValueGetValue(size as! AXValue, .cgSize, &extent) else { return nil }
        return CGRect(origin: origin, size: extent)
    }
}
