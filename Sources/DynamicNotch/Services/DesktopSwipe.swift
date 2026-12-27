import AppKit
import Combine

/// Con el gesto de cambiar de escritorio todo se desliza menos la isla, que está fija en todos y se quedaba pintada encima.
/// En cuanto empieza el gesto, su bolita y su música se guardan en la cámara y se borra el dibujo completo (el negro, la
/// sombra y la orilla): sólo queda el notch de verdad. Al llegar todo vuelve como estaba.
///
/// macOS avisa que cambió de escritorio hasta que termina, así que se escucha el gesto con el que el Dock lo hace (sólo
/// lectura). Con el teclado (Control + flecha) no hay gesto: ahí la isla se queda como siempre.
final class DesktopSwipe {
    static let shared = DesktopSwipe()

    enum Step: Equatable { case began, landed, cancelled }

    /// Lo que tarda el escritorio en acomodarse después de soltar (o en regresar, si no alcanzó)
    static let landingTime: TimeInterval = 0.8
    static let returnTime: TimeInterval = 0.35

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
            if let self, self.isSwiping, self.hasLetGo { self.show(after: 0.1) }
        }
    }

    // Tipos y campos de CGEvent sin nombre público: el gesto del Dock y sus datos
    private static let dockGesture: UInt32 = 30
    private static let kindField = CGEventField(rawValue: 110)!, axisField = CGEventField(rawValue: 123)!
    private static let phaseField = CGEventField(rawValue: 132)!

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
                swipe.handle(step)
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
        if isSwiping { show(after: 0) }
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

    func handle(_ step: Step) {
        switch step {
        case .began:
            hasLetGo = false
            if !isSwiping {
                // Llevando un archivo a otro escritorio, la isla sigue a la vista
                guard NSEvent.pressedMouseButtons == 0, !AppState.shared.isShelfDragTargeted,
                      !AppState.shared.isDropInvitationActive else { return }
                isSwiping = true
                hide()
            }
            // Cada movimiento lo renueva: si nunca llega el final del gesto, no se queda guardada
            show(after: 6)
        case .landed, .cancelled:
            guard isSwiping else { return }
            hasLetGo = true
            show(after: step == .landed ? Self.landingTime : Self.returnTime)
        }
    }

    /// Cerrada, primero se recoge hasta quedar del tamaño del notch y ya cerrada desaparece (así no se nota); abierta o con
    /// un aviso, se desvanece tal cual y regresa igual
    private func hide() {
        let state = AppState.shared, center = ActivityCenter.shared
        isTucked = (state.mode == .idle || state.mode == .compact) && center.expandedActivity == nil
        if isTucked { MenuBarSpace.shared.tuckAway(true) }
        let hasSomethingToTuck = isTucked && center.currentActivity == nil
        DispatchQueue.main.asyncAfter(deadline: .now() + (hasSomethingToTuck ? Self.tuckTime : 0)) { [weak self] in
            guard self?.isSwiping == true else { return }
            NotchWindowManager.shared.setVeiled(true, duration: hasSomethingToTuck ? 0.05 : 0.16)
        }
    }
    private var isTucked = false
    /// Lo que tarda en cerrarse completa
    static let tuckTime: TimeInterval = 0.34

    private func reveal() {
        // Recogida mide lo mismo que el notch: puede aparecer de golpe sin que se note
        NotchWindowManager.shared.setVeiled(false, duration: isTucked ? 0.05 : 0.2)
        // Se mide la app que quedó al frente antes de abrir: así sale de una vez del lado correcto
        if isTucked { MenuBarSpace.shared.untuckMeasuring() }
    }

    private func show(after delay: TimeInterval) {
        release?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.isSwiping else { return }
            self.isSwiping = false
            self.reveal()
        }
        release = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }
}
