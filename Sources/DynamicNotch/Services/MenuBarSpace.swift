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

    /// Lugar libre ya aplicado (ver `receive`)
    @Published private(set) var free = Free()
    /// Lados que la isla tiene abiertos AHORA. Si uno se queda, sólo se recoge el otro (`Motion.sliding`). Para cruzar de un
    /// lado al otro pasa por `.none`: cruzar no se ve (queda detrás de la cámara) y parecía un brinco.
    @Published private(set) var wings: Wings = .both
    /// Cómo está acomodado lo de adentro: sólo cambia mientras no se ve (`isContentGathered`)
    @Published private(set) var content: Wings = .both
    /// La portada y las barras están metidas en la cámara
    @Published private(set) var isContentGathered = false
    /// Qué movimiento va en curso, para darle su resorte
    private(set) var motion: Motion = .still
    enum Motion { case still, gathering, emerging, sliding }

    /// Lo que tarda en recogerse antes de salir por el otro lado
    static let gatherTime: TimeInterval = 0.3
    /// Lo que tarda lo de adentro en meterse; ahí cambia de lado
    static let contentGatherTime: TimeInterval = 0.2
    /// Lo que tarda una app en pasar al frente. macOS deja de refrescar la pantalla hasta ~0.65 s mientras aparecen sus
    /// ventanas (medido con Safari y otro programa animando al lado): lo que se mueva ahí no se ve, sólo brinca al final.
    /// Por eso no empieza a moverse hasta que la otra app ya llegó: si no, aparecía encogida de la nada.
    static let appSwitchTime: TimeInterval = 0.68
    /// Lo que se asoma al cambiar de canción
    static let peekTime: TimeInterval = 3
    /// Al estorbar se quita de inmediato; para volver espera a que te quedes en una app
    static let returnDelay: TimeInterval = 0.6

    /// Última medida de cada app: al volver a ella la isla se acomoda junto con el cambio, no después de medir
    private var known: [String: Free] = [:]
    private var waiting: (value: Free, work: DispatchWorkItem)?
    private var gatheredAt = Date.distantPast
    private var activatedAt = Date.distantPast

    /// Cuánto falta para que salga por el otro lado (las bolitas la esperan)
    var timeToEmerge: TimeInterval {
        max(0, Self.gatherTime - Date().timeIntervalSince(gatheredAt))
    }
    private var step = 0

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
                self?.activatedAt = Date()
                self?.applyKnown()
                // La barra tarda un instante en cambiar, y algunas apps agregan menús poco después de abrir
                for delay in [0.12, 0.9] { DispatchQueue.main.asyncAfter(deadline: .now() + delay) { self?.refresh() } }
            }
            .store(in: &cancellables)
        ScreenService.shared.$currentGeometry.removeDuplicates().dropFirst()
            .sink { [weak self] _ in
                DispatchQueue.main.async {
                    self?.known.removeAll() // medidas con otra pantalla u otra forma
                    self?.refresh()
                }
            }
            .store(in: &cancellables)
        AppState.shared.$yieldsToMenus.removeDuplicates().dropFirst()
            .sink { [weak self] _ in DispatchQueue.main.async { self?.refresh() } }
            .store(in: &cancellables)
        AppState.shared.$islandStyleByApp.removeDuplicates().dropFirst()
            .sink { [weak self] _ in DispatchQueue.main.async { self?.refresh() } }
            .store(in: &cancellables)
        MusicService.shared.$currentTrack.map { SongIdentity($0) }.removeDuplicates().dropFirst()
            // Que alcance a llegar su portada
            .debounce(for: .seconds(0.9), scheduler: DispatchQueue.main)
            .sink { [weak self] _ in self?.peek() }
            .store(in: &cancellables)
        timer = PacedTimer(every: 8, saving: 30) { [weak self] in
            guard AppState.shared.mode != .idle || !ActivityCenter.shared.activeActivities.isEmpty else { return }
            self?.refresh()
        }
        refresh()
    }

    func refresh() {
        guard AppState.shared.yieldsToMenus else { return receive(Free(), for: NSWorkspace.shared.menuBarOwningApplication?.bundleIdentifier) }
        guard !SystemIdleState.isScreenUnavailable, let app = NSWorkspace.shared.menuBarOwningApplication else { return }
        let geometry = ScreenService.shared.currentGeometry
        let screens = NSScreen.screens.map(\.frame)
        let pid = app.processIdentifier
        let id = app.bundleIdentifier
        queue.async { [weak self] in
            guard let items = Self.menuFrames(pid: pid) else { return }
            // La barra se repite en cada pantalla: cuenta la posición dentro de la suya
            let relative = items.map { item -> CGRect in
                let screen = screens.first { $0.minX <= item.midX && item.midX < $0.maxX }
                return item.offsetBy(dx: -(screen?.minX ?? 0), dy: 0)
            }
            let rest = geometry.notchBoundsInScreen.offsetBy(dx: -geometry.screenBounds.minX, dy: 0)
            let free = Self.free(menus: relative, island: rest)
            DispatchQueue.main.async {
                guard let self else { return }
                if let id { self.known[id] = free }
                // Si mientras se medía cambiaste de app, esta medida ya no aplica
                if NSWorkspace.shared.menuBarOwningApplication?.processIdentifier == pid { self.receive(free, for: id) }
            }
        }
    }

    private func applyKnown() {
        guard let id = NSWorkspace.shared.menuBarOwningApplication?.bundleIdentifier else { return }
        // Con algo elegido para la app no hace falta esperar a medirla
        if let value = AppState.shared.yieldsToMenus ? known[id] : Free() {
            receive(value, for: id)
        } else if style(for: id) != .automatic {
            receive(Free(), for: id)
        }
    }

    private func style(for id: String?) -> IslandAppStyle {
        id.flatMap { AppState.shared.islandStyleByApp[$0] } ?? .automatic
    }

    /// Mientras cambias de escritorio (DesktopSwipe) no hay lugar para nada; lo que se mida entre tanto se aplica al llegar
    func tuckAway(_ isTucked: Bool) {
        guard isTucked == (beforeTucking == nil) else { return }
        if isTucked {
            beforeTucking = waiting?.value ?? free
            waiting?.work.cancel()
            waiting = nil
            if free != Free(left: 0, right: 0) { apply(Free(left: 0, right: 0)) }
        } else {
            let value = beforeTucking ?? Free()
            beforeTucking = nil
            if value != free { apply(value) }
        }
    }
    private var beforeTucking: Free?

    func untuckMeasuring() {
        refresh()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { [weak self] in
            // Otro deslizamiento empezó mientras tanto: sigue guardada
            guard !DesktopSwipe.shared.isSwiping else { return }
            self?.tuckAway(false)
        }
    }

    private func receive(_ measured: Free, for id: String?) {
        let value = Self.adjusted(measured, to: style(for: id))
        if beforeTucking != nil {
            beforeTucking = value
            return
        }
        if value == waiting?.value { return }
        waiting?.work.cancel()
        waiting = nil
        guard value != free else { return }
        let arrival = Self.appSwitchTime - Date().timeIntervalSince(activatedAt)
        let delay = max(arrival, Self.mustWait(from: free, to: value) ? Self.returnDelay : 0)
        guard delay > 0 else { return apply(value) }
        let work = DispatchWorkItem { [weak self] in
            self?.waiting = nil
            self?.apply(value)
        }
        waiting = (value, work)
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    private func apply(_ value: Free) {
        free = value
        let target = Self.wings(value, wingWidth: NotchTuning.compactWingWidth)
        DNDLogger.log("MenuBarSpace: libre a la izquierda \(value.left), a la derecha \(value.right) → \(target)")
        move(to: target)
        DispatchQueue.main.async {
            ActivityCenter.shared.recalculateRoles()
            NotchWindowManager.shared.updateHitAreaForCurrentState()
        }
    }

    // MARK: - Movimiento

    private func move(to target: Wings) {
        step += 1
        let current = step
        // Sin música a la vista no hay nada que recoger
        guard AppState.shared.mode == .compact, ActivityCenter.shared.currentActivity == nil else {
            motion = .still
            if target != .none { content = target }
            isContentGathered = target == .none
            wings = target
            return
        }
        if Self.keepsASide(from: wings, to: target) {
            // El lado que se queda no se mueve de su lugar: la forma recoge (o abre) el otro mientras la portada cambia de
            // lado por dentro
            motion = .sliding
            isContentGathered = true
            wings = target
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.contentGatherTime) { [weak self] in
                guard let self, self.step == current else { return }
                self.content = target
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.02) { [weak self] in
                    guard let self, self.step == current else { return }
                    self.isContentGathered = false
                    self.settle(current)
                }
            }
            return
        }
        if wings != .none, target != wings {
            motion = .gathering
            gatheredAt = Date()
            isContentGathered = true
            wings = .none
        }
        guard target != wings else {
            // Un movimiento a medias que terminó donde mismo: que lo de adentro no se quede guardado
            if target != .none {
                content = target
                isContentGathered = false
            }
            return settle(current)
        }
        // Si todavía se está recogiendo, termina antes de salir
        DispatchQueue.main.asyncAfter(deadline: .now() + timeToEmerge) { [weak self] in
            guard let self, self.step == current else { return }
            self.content = target
            // Un cuadro después: primero se reacomoda lo de adentro (sin verse) y luego se abre
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.02) { [weak self] in
                guard let self, self.step == current else { return }
                self.motion = .emerging
                self.isContentGathered = false
                self.wings = target
                self.settle(current)
            }
        }
    }

    /// Guardada porque no cabe: al cambiar de canción se asoma un momento y se vuelve a guardar. No si tú elegiste
    /// guardarla en esa app, ni con el cursor en la barra (irías a un menú).
    private func peek() {
        guard beforeTucking == nil, wings == .none, motion == .still, AppState.shared.mode == .compact, MusicService.shared.currentTrack.isPlaying,
              ActivityCenter.shared.currentActivity == nil, ActivityCenter.shared.expandedActivity == nil,
              style(for: NSWorkspace.shared.menuBarOwningApplication?.bundleIdentifier) != .hidden,
              let top = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) })?.frame.maxY,
              top - NSEvent.mouseLocation.y > 45 else { return }
        move(to: .rightOnly)
        let current = step
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.peekTime) { [weak self] in
            guard let self, self.step == current else { return }
            self.move(to: Self.wings(self.free, wingWidth: NotchTuning.compactWingWidth))
        }
    }

    private func settle(_ current: Int) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { [weak self] in
            guard let self, self.step == current else { return }
            self.motion = .still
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

    /// Cuántas bolitas caben sin tapar menús. Las que no, esperan guardadas en la cámara. La de la izquierda sólo existe
    /// con lugar de los dos lados, así que lo que manda es la derecha.
    static func bubbleCapacity(_ free: Free, musicIsShown: Bool, gap: CGFloat, diameter: CGFloat, bothSides: Bool) -> Int {
        var wing: CGFloat = 0
        if musicIsShown {
            switch wings(free, wingWidth: NotchTuning.compactWingWidth) {
            case .both: wing = NotchTuning.compactWingWidth
            case .rightOnly: wing = NotchTuning.minimalWingWidth
            case .leftOnly, .none: wing = 0
            }
        }
        let first = wing + gap + diameter + margin
        guard free.right >= first else { return 0 }
        return bothSides || free.right >= first + diameter + 8 ? 2 : 1
    }

    /// Quitarse de un menú es urgente; volver a ocupar el lugar, no
    static func mustWait(from old: Free, to new: Free) -> Bool {
        new.left >= old.left && new.right >= old.right
    }

    /// Con un lado en común basta recoger o abrir el otro
    static func keepsASide(from old: Wings, to new: Wings) -> Bool {
        old != new && old != .none && new != .none && (old == .both || new == .both)
    }

    /// Lo que elegiste para la app, dicho como lugar libre: así todo lo demás (alas, bolitas, clics) lo respeta igual
    static func adjusted(_ free: Free, to style: IslandAppStyle) -> Free {
        switch style {
        case .automatic: return free
        case .full: return Free()
        case .cover: return Free(left: 0, right: free.right)
        case .hidden: return Free(left: 0, right: 0)
        }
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
