import AppKit
import Combine

/// Con el gesto de cambiar de escritorio todo se desliza menos la isla, que está fija en todos y se quedaba pintada encima.
/// La isla se cierra al ritmo de los dedos (y se vuelve a abrir si te regresas); ya del tamaño del notch se borra el dibujo
/// completo (el negro, la sombra y la orilla) y sólo queda el notch de verdad. Al llegar se abre como estaba.
///
/// macOS avisa que cambió de escritorio hasta que termina, así que se escucha el gesto con el que el Dock lo hace (sólo
/// lectura). Con el teclado (Control + flecha) no hay gesto: ahí la isla se queda como siempre.
final class DesktopSwipe {
    static let shared = DesktopSwipe()

    enum Step: Equatable { case began, landed, cancelled }

    /// Lo que tarda el escritorio en acomodarse después de soltar
    static let landingTime: TimeInterval = 0.8

    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var release: DispatchWorkItem?
    private var cancellable: AnyCancellable?
    private var spaceObserver: NSObjectProtocol?
    private(set) var isSwiping = false
    private var hasLetGo = false

    private init() {}

    func start() {
        guard cancellable == nil else { return }
        cancellable = AppState.shared.$hidesOnDesktopSwipe.removeDuplicates()
            .sink { [weak self] isOn in isOn ? self?.listen() : self?.stop() }
        spaceObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            // Ya llegó: no hace falta esperar todo el tiempo de cortesía
            if let self, self.isSwiping, self.hasLetGo { self.finish(after: 0.05) }
        }
    }

    // Tipos y campos de CGEvent sin nombre público: el gesto del Dock y sus datos
    private static let dockGesture: UInt32 = 30
    private static let kindField = CGEventField(rawValue: 110)!, axisField = CGEventField(rawValue: 123)!
    private static let phaseField = CGEventField(rawValue: 132)!, progressField = CGEventField(rawValue: 124)!

    private func listen() {
        guard tap == nil else { return }
        let port = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .tailAppendEventTap, options: .listenOnly,
                                     eventsOfInterest: CGEventMask(1) << Self.dockGesture, callback: { _, type, event, _ in
            let swipe = DesktopSwipe.shared
            if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                if let tap = swipe.tap { CGEvent.tapEnable(tap: tap, enable: true) }
            } else if type.rawValue == DesktopSwipe.dockGesture,
                      let step = DesktopSwipe.step(kind: event.getIntegerValueField(DesktopSwipe.kindField),
                                                   axis: event.getIntegerValueField(DesktopSwipe.axisField),
                                                   phase: event.getIntegerValueField(DesktopSwipe.phaseField)) {
                swipe.handle(step, progress: event.getDoubleValueField(DesktopSwipe.progressField))
            }
            return Unmanaged.passUnretained(event)
        }, userInfo: nil)
        guard let port else {
            DNDLogger.log("DesktopSwipe: sin permiso para escuchar el gesto")
            return
        }
        tap = port
        source = CFMachPortCreateRunLoopSource(nil, port, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: port, enable: true)
    }

    private func stop() {
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        if let tap { CFMachPortInvalidate(tap) }
        tap = nil
        source = nil
        if isSwiping { finish(after: 0) }
    }

    /// Sólo de lado: hacia arriba o abajo es Mission Control, donde la isla no estorba
    static func step(kind: Int64, axis: Int64, phase: Int64) -> Step? {
        guard kind == 23, axis == 1 else { return nil }
        switch phase {
        case 1, 2: return .began
        case 4: return .landed
        case 8: return .cancelled
        default: return nil
        }
    }

    /// Con este avance del gesto (1 = un escritorio completo) ya está cerrada
    static let closedAt = 0.28

    static func fold(progress: Double) -> CGFloat { CGFloat(min(1, abs(progress) / closedAt)) }

    func handle(_ step: Step, progress: Double) {
        switch step {
        case .began:
            hasLetGo = false
            if !isSwiping {
                // Llevando un archivo a otro escritorio, la isla sigue a la vista
                guard NSEvent.pressedMouseButtons == 0, !AppState.shared.isShelfDragTargeted,
                      !AppState.shared.isDropInvitationActive else { return }
                release?.cancel()
                IslandPresence.shared.ensureEverywhere("al empezar a deslizar")
                isSwiping = true
                let state = AppState.shared, center = ActivityCenter.shared
                let isClosed = (state.mode == .idle || state.mode == .compact) && center.expandedActivity == nil
                    && center.currentActivity?.style != .card && !AgentActivityProvider.shared.isProgressHUDExpanded
                IslandFold.shared.begin(isClosed ? .fold : .fade)
            }
            IslandFold.shared.follow(Self.fold(progress: progress))
            // Cada movimiento lo renueva: si nunca llega el final del gesto, no se queda guardada
            finish(after: 6)
        case .landed:
            guard isSwiping else { return }
            hasLetGo = true
            IslandFold.shared.close()
            finish(after: Self.landingTime)
        case .cancelled:
            guard isSwiping else { return }
            release?.cancel()
            isSwiping = false
            IslandFold.shared.open()
            MenuBarSpace.shared.applyHeld(animated: true)
        }
    }

    /// Ya en el otro escritorio: primero se acomoda para la app que quedó al frente, sin verse, y luego se abre
    private func finish(after delay: TimeInterval) {
        release?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.isSwiping else { return }
            IslandPresence.shared.ensureHere()
            MenuBarSpace.shared.refresh()
            let open = DispatchWorkItem { [weak self] in
                guard let self, self.isSwiping else { return }
                MenuBarSpace.shared.applyHeld(animated: false)
                self.isSwiping = false
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) {
                    if !self.isSwiping { IslandFold.shared.open() }
                }
            }
            self.release = open
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1, execute: open)
        }
        release = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }
}
