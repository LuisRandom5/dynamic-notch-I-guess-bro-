import AppKit
import ApplicationServices
import Combine

/// Cuánto lugar dejan los menús de la app activa (Archivo, Edición…) a cada lado de la isla. Con muchos menús llegan
/// hasta el notch, y las alas y las bolitas los tapaban y se quedaban con sus clics.
///
/// Se leen por accesibilidad (sólo la posición de los menús) al cambiar de app y, por si la app cambia los suyos, cada
/// tanto mientras la isla muestra algo. Sin permiso de accesibilidad se supone que hay lugar.
///
/// Vale para cualquier app. A la derecha también cuentan los íconos de la barra (MenuBarIcons), y si la barra está escondida,
/// como en pantalla completa, todo el espacio es de la isla (MenuBarVisibility).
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
    static let contentGatherTime: TimeInterval = 0.16
    /// Lo que se asoma al cambiar de canción
    static let peekTime: TimeInterval = 3
    /// Al estorbar se quita de inmediato; para volver espera a que te quedes en una app
    static let returnDelay: TimeInterval = 0.25
    /// Mientras otra app pasa al frente, macOS puede congelar la isla (ver AppSwitch) y el movimiento
    /// se veía como un corte. Empezando cuando ya llegó, se ve completo.
    static let activationTime: TimeInterval = 0.25

    /// Última medida de cada app: al volver a ella la isla se acomoda junto con el cambio, no después de medir. Se guarda para
    /// que también valga la primera vez tras abrir Dynamic Notch.
    private var known: [String: Free] = [:]
    private static let knownKey = "menuBarSpaceKnown"
    /// Las medidas dependen de la pantalla y de la forma de la isla
    private var knownPlace: String { Self.place(ScreenService.shared.currentGeometry) }

    private static func place(_ island: SurfaceGeometry) -> String {
        "\(Int(island.screenBounds.width))x\(Int(island.width))"
    }

    private func loadKnown() {
        let saved = (UserDefaults.standard.dictionary(forKey: Self.knownKey) as? [String: [String: [Double]]])?[knownPlace] ?? [:]
        known = saved.compactMapValues(Self.free(saved:))
    }

    /// Sin límite se guarda como un número enorme (`infinity` no cabe en las preferencias de algunas versiones)
    private static let unlimited = 100_000.0

    static func free(saved: [Double]) -> Free? {
        guard saved.count == 2 else { return nil }
        // De regreso a `infinity`: si no, la primera medida de verdad parecía otra y movía la isla dos veces
        let sides = saved.map { $0 >= unlimited ? CGFloat.infinity : CGFloat($0) }
        return Free(left: sides[0], right: sides[1])
    }

    static func saved(_ free: Free) -> [Double] {
        [min(Double(free.left), unlimited), min(Double(free.right), unlimited)]
    }

    private func remember(_ free: Free, for id: String) {
        guard known[id] != free else { return }
        known[id] = free
        // Las de otras pantallas se conservan: las usan las islas gemelas, y sirven al volver
        var all = UserDefaults.standard.dictionary(forKey: Self.knownKey) ?? [:]
        if all.count > 5, all[knownPlace] == nil { all.removeAll() }
        all[knownPlace] = known.mapValues(Self.saved)
        UserDefaults.standard.set(all, forKey: Self.knownKey)
    }

    /// Lugar libre junto a la isla gemela de otra pantalla: lo último que se midió ahí con la app de ahora. Sin medida, se
    /// supone que cabe (un monitor casi siempre tiene lugar de sobra).
    func lastKnown(on island: SurfaceGeometry) -> Free {
        guard let id = NSWorkspace.shared.menuBarOwningApplication?.bundleIdentifier else { return Free() }
        let place = (UserDefaults.standard.dictionary(forKey: Self.knownKey) as? [String: [String: [Double]]])?[Self.place(island)]
        guard AppState.shared.yieldsToMenus else { return Self.adjusted(Free(), to: style(for: id)) }
        var free = place?[id].flatMap(Self.free(saved:)) ?? Free()
        if let iconsWidth { free.right = min(free.right, max(0, island.screenBounds.maxX - iconsWidth + MenuBarIcons.padding - island.notchBoundsInScreen.maxX)) }
        return Self.adjusted(free, to: style(for: id))
    }
    /// Lo que ocupan los íconos desde la orilla derecha: lo mismo en todas las pantallas
    private var iconsWidth: CGFloat?
    private var waiting: (value: Free, work: DispatchWorkItem)?
    private var gatheredAt = Date.distantPast

    /// Cuánto falta para que salga por el otro lado (las bolitas la esperan)
    var timeToEmerge: TimeInterval {
        max(0, Self.gatherTime - Date().timeIntervalSince(gatheredAt))
    }
    private var step = 0
    /// A dónde va (o dónde se quedó): otra medida que da lo mismo no interrumpe el movimiento
    private var destination: Wings = .both
    private var activatedAt = Date.distantPast

    /// Aire entre el último menú y la isla
    static let margin: CGFloat = 4

    private let queue = DispatchQueue(label: "com.luisrandom.DynamicNotch.MenuBarSpace", qos: .userInitiated)
    private var cancellables: Set<AnyCancellable> = []
    private var timer: PacedTimer?
    private let icons = MenuBarIcons()
    /// Lugar hasta el primer ícono de la derecha
    private var iconsFree: CGFloat = .infinity
    private var iconsReadAt = Date.distantPast
    private var bar = MenuBarVisibility()
    private var barTimer: PacedTimer?
    /// Lo último medido, para acomodarse si cambian los íconos o se esconde la barra
    private var latest: (menus: Free, id: String?)?

    private init() {}

    func start() {
        guard timer == nil else { return }
        loadKnown()
        NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didActivateApplicationNotification)
            .sink { [weak self] _ in
                self?.activatedAt = Date()
                self?.applyKnown()
                // La barra tarda un instante en cambiar, y algunas apps agregan menús poco después de abrir (o todavía no
                // contestan mientras arrancan)
                for delay in [0.05, 0.25, 0.9, 2.5] { DispatchQueue.main.asyncAfter(deadline: .now() + delay) { self?.refresh() } }
            }
            .store(in: &cancellables)
        ScreenService.shared.$currentGeometry.removeDuplicates().dropFirst()
            .sink { [weak self] _ in
                DispatchQueue.main.async {
                    self?.loadKnown() // las otras eran de otra pantalla u otra forma
                    // Los íconos ocupan lo mismo en todas las pantallas
                    if let self, let iconsWidth = self.iconsWidth {
                        let island = ScreenService.shared.currentGeometry
                        self.iconsFree = max(0, island.screenBounds.maxX - iconsWidth + MenuBarIcons.padding - island.notchBoundsInScreen.maxX)
                    }
                    self?.applyKnown()
                    self?.iconsReadAt = .distantPast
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
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            NSWorkspace.shared.notificationCenter.publisher(for: name)
                // Su ícono tarda un poco en salir
                .debounce(for: .seconds(2), scheduler: DispatchQueue.main)
                .sink { [weak self] _ in
                    self?.queue.async { self?.icons.forgetOwners() }
                    self?.iconsReadAt = .distantPast
                    self?.refresh()
                }
                .store(in: &cancellables)
        }
        NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.activeSpaceDidChangeNotification)
            .sink { [weak self] _ in self?.checkBar() }
            .store(in: &cancellables)
        checkBar()
        timer = PacedTimer(every: 8, saving: 30) { [weak self] in
            guard AppState.shared.mode != .idle || !ActivityCenter.shared.activeActivities.isEmpty else { return }
            self?.refresh()
        }
        refresh()
    }

    func refresh() {
        guard AppState.shared.yieldsToMenus else { return receive(Free(), for: NSWorkspace.shared.menuBarOwningApplication?.bundleIdentifier) }
        checkBar()
        readIcons()
        guard !SystemIdleState.isScreenUnavailable, let app = NSWorkspace.shared.menuBarOwningApplication else { return }
        let geometry = ScreenService.shared.currentGeometry
        let screens = MenuBarScreens.current
        let pid = app.processIdentifier
        let id = app.bundleIdentifier
        queue.async { [weak self] in
            guard let items = Self.menuFrames(pid: pid) else { return }
            // La barra se repite en cada pantalla: cuenta la posición dentro de la suya
            let relative = items.map { item -> CGRect in
                let screen = MenuBarScreens.home(of: item, in: screens)
                return item.offsetBy(dx: -(screen?.minX ?? 0), dy: 0)
            }
            let rest = geometry.notchBoundsInScreen.offsetBy(dx: -geometry.screenBounds.minX, dy: 0)
            let free = Self.free(menus: relative, island: rest)
            DispatchQueue.main.async {
                // Si se mudó de pantalla mientras tanto, la medida es de la otra
                guard let self, geometry == ScreenService.shared.currentGeometry else { return }
                if let id { self.remember(free, for: id) }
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
        } else if style(for: id) != .automatic || bar.isHidden {
            receive(Free(), for: id)
        }
    }

    // MARK: - Íconos y barra escondida

    private func readIcons() {
        // Casi nunca cambian: al ir y venir entre apps no se vuelven a leer
        guard Date().timeIntervalSince(iconsReadAt) > 5, !SystemIdleState.isScreenUnavailable else { return }
        iconsReadAt = Date()
        let geometry = ScreenService.shared.currentGeometry
        let island = geometry.notchBoundsInScreen
        let screens = MenuBarScreens.current
        // Los procesos sin interfaz (cada pestaña de Safari es uno) no tienen íconos y tardan en contestar
        let apps = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy != .prohibited }.map(\.processIdentifier)
        queue.async { [weak self] in
            guard let self else { return }
            let first = self.icons.leftmost(after: island.midX, apps: apps, screens: screens, rightEdge: geometry.screenBounds.maxX)
            let free = first.map { max(0, $0 + MenuBarIcons.padding - island.maxX) } ?? .infinity
            DispatchQueue.main.async {
                self.iconsWidth = first.map { geometry.screenBounds.maxX - $0 }
                guard free != self.iconsFree else { return }
                self.iconsFree = free
                DNDLogger.log("MenuBarSpace: los íconos de la barra dejan \(free) a la derecha")
                self.reapply()
            }
        }
    }

    private func checkBar() {
        let screen = ScreenService.shared.currentGeometry.screenBounds, mouse = NSEvent.mouseLocation
        let distance = screen.contains(CGPoint(x: mouse.x, y: mouse.y - 1)) ? screen.maxY - mouse.y : .infinity
        let new = bar.updated(hidesItself: MenuBarVisibility.hidesItselfNow, distance: distance)
        // Sólo mientras se esconda sola hace falta estar al pendiente del cursor
        if new.hidesItself, barTimer == nil {
            barTimer = PacedTimer(every: 0.25, saving: 0.4) { [weak self] in self?.checkBar() }
        } else if !new.hidesItself {
            barTimer?.invalidate()
            barTimer = nil
        }
        guard new != bar else { return }
        let changed = new.isHidden != bar.isHidden
        bar = new
        if changed {
            DNDLogger.log("MenuBarSpace: la barra \(new.isHidden ? "está escondida → todo el espacio es de la isla" : "está a la vista")")
            reapply()
        }
    }

    private func reapply() {
        if let latest { receive(latest.menus, for: latest.id) }
    }

    var diagnostics: [String: Any] {
        ["apps": known.mapValues(Self.saved), "icons": min(Double(iconsFree), Self.unlimited), "barHidden": bar.isHidden,
         "hidesItself": bar.hidesItself, "free": Self.saved(free), "wings": "\(wings)"]
    }

    /// Lo que de verdad queda libre con esos menús
    static func actual(menus: Free, icons: CGFloat, barIsHidden: Bool) -> Free {
        barIsHidden ? Free() : Free(left: menus.left, right: min(menus.right, icons))
    }

    private func style(for id: String?) -> IslandAppStyle {
        id.flatMap { AppState.shared.islandStyleByApp[$0] } ?? .automatic
    }

    /// Lo que se midió mientras cambiabas de escritorio (DesktopSwipe): se aplica al llegar, con la isla cerrada
    private var held: Free?

    func applyHeld(animated: Bool) {
        guard let value = held else { return }
        held = nil
        waiting?.work.cancel()
        waiting = nil
        guard value != free else { return }
        if animated { return apply(value) }
        snap(to: value)
    }

    /// Acomodarse de una vez, sin movimiento: la isla está cerrada o no se ve
    private func snap(to value: Free) {
        free = value
        let target = Self.wings(value, wingWidth: NotchTuning.compactWingWidth)
        DNDLogger.log("MenuBarSpace: al llegar, libre a la izquierda \(value.left), a la derecha \(value.right) → \(target)")
        step += 1
        destination = target
        motion = .still
        if target != .none { content = target }
        isContentGathered = target == .none
        wings = target
        ActivityCenter.shared.recalculateRoles()
        NotchWindowManager.shared.updateHitAreaForCurrentState()
    }

    private func receive(_ measured: Free, for id: String?) {
        latest = (measured, id)
        let actual = AppState.shared.yieldsToMenus ? Self.actual(menus: measured, icons: iconsFree, barIsHidden: bar.isHidden) : Free()
        let value = Self.adjusted(actual, to: style(for: id))
        if DesktopSwipe.shared.isSwiping {
            held = value
            return
        }
        // Cambiando de pantalla: llega ya acomodada (TwinIslands)
        if TwinIslands.shared.isTrading {
            waiting?.work.cancel()
            waiting = nil
            if value != free { snap(to: value) }
            return
        }
        if value == waiting?.value { return }
        waiting?.work.cancel()
        waiting = nil
        guard value != free else { return }
        let delay = Self.delay(from: free, to: value, sinceActivation: Date().timeIntervalSince(activatedAt))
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
        if target != destination { move(to: target) }
        DispatchQueue.main.async {
            ActivityCenter.shared.recalculateRoles()
            NotchWindowManager.shared.updateHitAreaForCurrentState()
        }
    }

    // MARK: - Movimiento

    private func move(to target: Wings) {
        step += 1
        destination = target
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
        guard !DesktopSwipe.shared.isSwiping, wings == .none, motion == .still, AppState.shared.mode == .compact, MusicService.shared.currentTrack.isPlaying,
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

    static func delay(from old: Free, to new: Free, sinceActivation: TimeInterval) -> TimeInterval {
        max(mustWait(from: old, to: new) ? returnDelay : 0, activationTime - max(0, sinceActivation), 0)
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
        let bar = AXReader.value(app, kAXMenuBarAttribute)
        // Contesta que no tiene menús (algunos juegos y herramientas): hay lugar. Antes se quedaba la medida de la app anterior
        if bar.error == .noValue || bar.error == .attributeUnsupported { return [] }
        guard let bar = bar.value, CFGetTypeID(bar) == AXUIElementGetTypeID(),
              let menus = AXReader.children(bar as! AXUIElement) else { return nil }
        return menus.compactMap(AXReader.frame)
    }
}
