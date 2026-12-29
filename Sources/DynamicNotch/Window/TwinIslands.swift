import AppKit
import Combine
import SwiftUI

/// Una isla en cada pantalla ("En todas"). La de verdad (`NotchWindowManager`) está siempre donde anda el cursor y hace todo:
/// abrirse, avisar, recibir archivos. Las demás pantallas tienen una gemela que sólo enseña lo que se ve con la isla cerrada:
/// música, bolitas y temporizador.
///
/// Al pasar a otra pantalla no se nota el cambio: la gemela de allá ya estaba, la isla llega escondida, se acomoda y toma su
/// lugar; la de aquí se queda en el suyo.
final class TwinIslands {
    static let shared = TwinIslands()

    /// Lo que tarda la isla en tomar la forma de la otra pantalla (notch ↔ cápsula), sin que se vea
    static let settleTime: TimeInterval = 0.5

    final class Twin: ObservableObject {
        let screen: ScreenService
        let panel: TwinPanel
        @Published var wings: MenuBarSpace.Wings = .both
        @Published var free = MenuBarSpace.Free()
        var isShown = false

        init(geometry: SurfaceGeometry) {
            screen = ScreenService(fixed: geometry)
            panel = TwinPanel()
        }
    }

    private var twins: [CGDirectDisplayID: Twin] = [:]
    private var cancellables: Set<AnyCancellable> = []
    /// La isla ya llegó y se ve; mientras no, su lugar lo cubre la gemela
    private var isSettled = true
    private var tradeId = 0

    private init() {}

    var isActive: Bool { AppState.shared.islandScreenPlacement == .everywhere && NSScreen.screens.count > 1 }

    func start() {
        guard cancellables.isEmpty else { return }
        ScreenService.shared.isBusy = { Self.isIslandBusy }
        let workspace = NSWorkspace.shared.notificationCenter
        // Después de que ScreenService acomode la isla
        NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .sink { [weak self] _ in DispatchQueue.main.async { self?.rebuild() } }
            .store(in: &cancellables)
        for preference in [AppState.shared.$islandScreenPlacement.map { _ in () }.eraseToAnyPublisher(), AppState.shared.$islandStyle.map { _ in () }.eraseToAnyPublisher(),
                           AppState.shared.$islandFitsMenuBar.map { _ in () }.eraseToAnyPublisher(), AppState.shared.$islandTopInset.map { _ in () }.eraseToAnyPublisher()] {
            preference.dropFirst().sink { [weak self] _ in DispatchQueue.main.async { self?.rebuild() } }.store(in: &cancellables)
        }
        workspace.publisher(for: NSWorkspace.activeSpaceDidChangeNotification)
            .sink { [weak self] _ in
                self?.show()
                // Mientras dura el cambio, macOS todavía da el escritorio de antes
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { self?.show() }
            }
            .store(in: &cancellables)
        // Las alas, con los menús de la app de ahora (con la misma espera que la isla, ver MenuBarSpace.activationTime)
        workspace.publisher(for: NSWorkspace.didActivateApplicationNotification)
            .delay(for: .seconds(MenuBarSpace.activationTime), scheduler: DispatchQueue.main)
            .sink { [weak self] _ in self?.measure() }
            .store(in: &cancellables)
        MenuBarSpace.shared.$free.dropFirst().receive(on: DispatchQueue.main).sink { [weak self] _ in self?.measure() }.store(in: &cancellables)
        // Tras dormir o bloquear, macOS a veces deja ventanas amarradas a un escritorio: nuevas
        NotificationCenter.default.publisher(for: SystemIdleState.didChange)
            .debounce(for: .seconds(1), scheduler: DispatchQueue.main)
            .sink { [weak self] _ in
                guard let self, self.isActive, !SystemIdleState.isScreenUnavailable else { return }
                self.removeAll()
                self.rebuild()
            }
            .store(in: &cancellables)
        rebuild()
    }

    /// Hay algo abierto o en curso: la isla se queda donde está aunque el cursor pase a otra pantalla
    private static var isIslandBusy: Bool {
        let state = AppState.shared, center = ActivityCenter.shared
        return state.isIslandOpen || center.expandedActivity != nil || center.isFusing || center.currentActivity?.style == .card
            || AgentActivityProvider.shared.isProgressHUDExpanded || state.isDropInvitationActive || DesktopSwipe.shared.isSwiping
    }

    // MARK: - Una por pantalla

    private func removeAll() {
        twins.values.forEach { $0.panel.orderOut(nil) }
        twins.removeAll()
    }

    private func rebuild() {
        guard isActive else { return removeAll() }
        let screens = NSScreen.screens
        var kept: [CGDirectDisplayID: Twin] = [:]
        for (index, screen) in screens.enumerated() {
            guard let id = Self.displayId(screen) else { continue }
            let geometry = ScreenService.surface(at: index, screens: screens)
            let twin = twins[id] ?? make(geometry, on: id)
            twin.screen.fix(geometry)
            twin.panel.place(for: geometry)
            kept[id] = twin
        }
        twins.filter { kept[$0.key] == nil }.values.forEach { $0.panel.orderOut(nil) }
        twins = kept
        measure()
        show()
    }

    private func make(_ geometry: SurfaceGeometry, on display: CGDirectDisplayID) -> Twin {
        let twin = Twin(geometry: geometry)
        let view = TwinIslandView(twin: twin) { [weak self] in self?.open(on: display) }
            .environmentObject(AppState.shared)
            .environmentObject(twin.screen)
            .environmentObject(MusicService.shared)
            .environmentObject(BatteryService.shared)
        let host = NSHostingView(rootView: view)
        host.wantsLayer = true
        host.layer?.backgroundColor = .clear
        twin.panel.contentView = host
        twin.panel.alphaValue = 0
        return twin
    }

    private static func displayId(_ screen: NSScreen?) -> CGDirectDisplayID? {
        screen?.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
    }

    private func measure() {
        for twin in twins.values {
            let free = MenuBarSpace.shared.lastKnown(on: twin.screen.currentGeometry)
            let wings = MenuBarSpace.wings(free, wingWidth: NotchTuning.compactWingWidth)
            if twin.free != free { twin.free = free }
            if twin.wings != wings { twin.wings = wings }
        }
    }

    /// La de la pantalla donde está la isla se esconde debajo de ella; en pantalla completa no va ninguna
    private func show() {
        let here = Self.displayId(ScreenService.shared.targetScreen)
        for screen in NSScreen.screens {
            guard let id = Self.displayId(screen), let twin = twins[id] else { continue }
            let isShown = Self.isShown(isHere: id == here, islandIsSettled: isSettled, isFullScreen: Spaces.isFullScreen(screen))
            guard isShown != twin.isShown else { continue }
            twin.isShown = isShown
            twin.panel.alphaValue = isShown ? 1 : 0
            twin.panel.ignoresMouseEvents = !isShown
            if isShown { below(twin) }
        }
    }

    static func isShown(isHere: Bool, islandIsSettled: Bool, isFullScreen: Bool) -> Bool {
        !isFullScreen && !(isHere && islandIsSettled)
    }

    private func below(_ twin: Twin) {
        twin.panel.orderFrontRegardless()
        if let island = NotchWindowManager.shared.panel { twin.panel.order(.below, relativeTo: island.windowNumber) }
    }

    // MARK: - Cambiar de pantalla

    var isTrading: Bool { !isSettled }

    /// La isla se va a donde está la gemela de otra pantalla
    func trade() {
        tradeId += 1
        let id = tradeId
        isSettled = false
        // Primero aparece la gemela de aquí, debajo; un cuadro después se quita la isla. Al revés, parpadeaba
        show()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.034) { [weak self] in
            guard let self, self.tradeId == id else { return }
            // A donde toque AHORA: el cursor pudo regresar, o el monitor irse
            let manager = NotchWindowManager.shared
            manager.panel?.alphaValue = 0
            manager.panel?.setFrame(manager.restingFrame(for: ScreenService.shared.currentGeometry), display: true, animate: false)
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.settleTime) { [weak self] in
                guard let self, self.tradeId == id else { return }
                self.settle()
            }
        }
    }

    private func settle() {
        guard !isSettled else { return }
        tradeId += 1
        NotchWindowManager.shared.reveal()
        NotchWindowManager.shared.updateHitAreaForCurrentState()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.034) { [weak self] in
            self?.isSettled = true
            self?.show()
        }
    }

    /// Clic en una gemela: la isla se abre ahí
    private func open(on display: CGDirectDisplayID) {
        // El clic pudo llegar antes de que se revisara dónde anda el cursor
        ScreenService.shared.updateScreenGeometry()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
            guard Self.displayId(ScreenService.shared.targetScreen) == display else { return }
            self?.settle()
            if let activity = ActivityCenter.shared.currentActivity, activity.style != .card {
                ActivityCenter.shared.handleTap()
            } else {
                AppState.shared.expand()
            }
        }
    }

    var diagnostics: [[String: Any]] {
        twins.map { id, twin in
            ["display": Int(id), "shown": twin.isShown, "frame": "\(twin.panel.frame)", "kind": twin.screen.currentGeometry.kind.rawValue,
             "wings": "\(twin.wings)", "window": twin.panel.windowNumber]
        }
    }
}

/// Sólo del tamaño de la isla cerrada con sus bolitas
final class TwinPanel: NSPanel {
    static let size = CGSize(width: 520, height: 80)

    init() {
        super.init(contentRect: NSRect(origin: .zero, size: Self.size), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isReleasedWhenClosed = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        level = .statusBar
        appearance = NSAppearance(named: .darkAqua)
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .stationary]
        isMovable = false
        hidesOnDeactivate = false
        ignoresMouseEvents = true
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    /// Igual que NotchPanel: si no, macOS apaga el vidrio
    @objc func _hasActiveAppearance() -> Bool { true }

    func place(for geometry: SurfaceGeometry) {
        setFrame(NSRect(x: geometry.centerX - Self.size.width / 2, y: geometry.screenBounds.maxY - geometry.topInset - Self.size.height,
                        width: Self.size.width, height: Self.size.height), display: true)
    }
}
