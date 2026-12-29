import AppKit
import Combine

/// ¿El usuario está viendo la app de una actividad? Como en el iPhone, la actividad de una app no sale en la
/// isla mientras esa app está a la vista (p. ej. la ventana de Claude abierta en el otro monitor).
///
/// "A la vista" = una ventana suya en pantalla (en el escritorio actual de cualquier monitor) con al menos un
/// cuarto de su área sin tapar por otras ventanas. Se revisa cada segundo fuera del hilo principal, y sólo
/// mientras haya actividades con app propia.
public final class AppVisibilityMonitor: ObservableObject {
    public static let shared = AppVisibilityMonitor()

    /// Lo que se sabe: de las que faltan en `checked` todavía no se ha visto si están a la vista
    struct Reading: Equatable {
        var visible: Set<String> = []
        var checked: Set<String> = []

        /// La primera vez de una app se cree lo que se ve; después, un cambio tiene que repetirse (evita parpadeos)
        func next(seen: Set<String>, targets: Set<String>, confirms: Bool) -> Reading {
            let new = targets.subtracting(checked)
            var visible = confirms ? seen : self.visible.intersection(targets)
            visible = visible.subtracting(new).union(seen.intersection(new))
            return Reading(visible: visible, checked: targets)
        }
    }
    @Published private(set) var reading = Reading()

    /// Apps (bundle id) que el usuario tiene a la vista
    public var visibleBundleIds: Set<String> { reading.visible }

    private let queue = DispatchQueue(label: "com.luisrandom.DynamicNotch.AppVisibility", qos: .utility)
    private var timer: PacedTimer?
    private var watched: Set<String> = []
    private var observers: [NSObjectProtocol] = []
    /// Lectura distinta de la publicada que espera confirmarse con la siguiente (evita parpadeos)
    private var pendingVisible: Set<String>?

    private init() {}

    /// Apps a vigilar (las de las actividades activas); sin ninguna, el monitor se detiene
    public func watch(_ bundleIds: Set<String>) {
        guard bundleIds != watched else { return }
        watched = bundleIds
        if bundleIds.isEmpty {
            timer?.invalidate()
            timer = nil
            // Al volver a vigilar se registran de nuevo: sin quitarlos se acumulaban y cada cambio de app
            // disparaba varias revisiones
            observers.forEach { NSWorkspace.shared.notificationCenter.removeObserver($0) }
            observers.removeAll()
            pendingVisible = nil
            if reading != Reading() { reading = Reading() }
            return
        }
        if timer == nil {
            // Cambiar de app o de escritorio se revisa al instante (abajo); esto es para ventanas que se mueven
            timer = PacedTimer(every: 1.0, saving: 3) { [weak self] in self?.refresh() }
            let center = NSWorkspace.shared.notificationCenter
            for name in [NSWorkspace.didActivateApplicationNotification,
                         NSWorkspace.didHideApplicationNotification, NSWorkspace.didUnhideApplicationNotification] {
                observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                    self?.checkFront(waiting: true)
                    // El cambio de ventanas tarda un instante en reflejarse
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { self?.refresh() }
                })
            }
            // Cambio de escritorio: mientras dura la transición de macOS salen en pantalla ventanas de los dos
            // escritorios (la app podía "verse" un instante y la bolita se escondía y volvía a salir). Se revisa
            // cuando la transición ya terminó.
            observers.append(center.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
                self?.checkFront()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { self?.refresh() }
            })
        }
        refresh()
    }

    /// La app que acaba de pasar al frente se está viendo: no hay nada que confirmar. Esperando, su bolita alcanzaba a
    /// pasarse al otro lado de la isla (que se acomoda a los 0.25 s) y luego se escondía.
    ///
    /// Se busca de inmediato pero se dice hasta `frontTime`: mientras otra app pasa al frente macOS puede dejar de pintar la
    /// isla, y la bolita desaparecía de un corte. Va justo antes de que la isla se acomode, para que la bolita no cambie de lado.
    private static let frontTime = MenuBarSpace.activationTime - 0.03

    private func checkFront(waiting: Bool = false) {
        let asked = Date()
        guard let front = NSWorkspace.shared.frontmostApplication, let id = front.bundleIdentifier, watched.contains(id),
              !reading.visible.contains(id) else { return }
        let pid = front.processIdentifier
        queue.async { [weak self] in
            // Sin ventanas en este escritorio (cerradas, o todavía va en camino) no se está viendo
            guard Self.windows().contains(where: { $0.pid == pid && $0.bounds.width > 120 && $0.bounds.height > 120 }) else { return }
            let left = waiting ? max(0, Self.frontTime - Date().timeIntervalSince(asked)) : 0
            DispatchQueue.main.asyncAfter(deadline: .now() + left) {
                guard let self, self.watched.contains(id), !self.reading.visible.contains(id),
                      NSWorkspace.shared.frontmostApplication?.processIdentifier == pid else { return }
                self.pendingVisible = nil
                self.reading.visible.insert(id)
                self.reading.checked.insert(id)
            }
        }
    }

    private func refresh() {
        let targets = watched
        guard !targets.isEmpty else { return }
        guard !SystemIdleState.isScreenUnavailable else {
            // Nadie ve nada: que ninguna actividad se quede esperando la primera lectura
            if reading.checked != targets { reading = reading.next(seen: [], targets: targets, confirms: false) }
            return
        }
        let pidsByBundle: [String: Set<pid_t>] = Dictionary(uniqueKeysWithValues: targets.map { id in
            (id, Set(NSRunningApplication.runningApplications(withBundleIdentifier: id).map(\.processIdentifier)))
        })
        let front = NSWorkspace.shared.frontmostApplication?.processIdentifier
        queue.async { [weak self] in
            let visible = Self.visibleBundles(pidsByBundle: pidsByBundle, front: front, windows: Self.windows())
            DispatchQueue.main.async {
                guard let self = self, targets == self.watched else { return }
                if self.reading.checked != targets { self.reading = self.reading.next(seen: visible, targets: targets, confirms: false) }
                guard visible != self.visibleBundleIds else {
                    self.pendingVisible = nil
                    return
                }
                // Un cambio cuenta sólo si dos lecturas seguidas coinciden: una ventana a medio animar (cambio de
                // escritorio, Mission Control, minimizar) no hace brincar la bolita
                if self.pendingVisible == visible {
                    self.pendingVisible = nil
                    self.reading = self.reading.next(seen: visible, targets: targets, confirms: true)
                } else {
                    self.pendingVisible = visible
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in self?.refresh() }
                }
            }
        }
    }

    /// Las ventanas normales en pantalla, de adelante hacia atrás
    private static func windows() -> [(pid: pid_t, bounds: CGRect)] {
        let ownPID = ProcessInfo.processInfo.processIdentifier
        let all = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        return all.compactMap { info in
            guard (info[kCGWindowLayer as String] as? Int) == 0,
                  let pid = info[kCGWindowOwnerPID as String] as? Int32, pid != ownPID,
                  (info[kCGWindowAlpha as String] as? Double ?? 1) > 0.1,
                  let dict = info[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: dict),
                  bounds.width > 40, bounds.height > 40 else { return nil }
            return (pid, bounds)
        }
    }

    /// Una ventana se ve si suficientes puntos de su área no caen
    /// dentro de alguna ventana normal que esté delante
    /// La app del frente cuenta aunque la lista diga que la tapan: al cambiar de app, la anterior sigue encima cerca de un segundo
    static func visibleBundles(pidsByBundle: [String: Set<pid_t>], front: pid_t?, windows: [(pid: pid_t, bounds: CGRect)]) -> Set<String> {
        var occluders: [CGRect] = []
        var visible: Set<String> = []
        for (pid, bounds) in windows {
            if let bundle = pidsByBundle.first(where: { $0.value.contains(pid) })?.key,
               !visible.contains(bundle), bounds.width > 120, bounds.height > 120,
               pid == front || visibleFraction(of: bounds, under: occluders) >= 0.25 {
                visible.insert(bundle)
            }
            occluders.append(bounds)
        }
        return visible
    }

    /// Fracción de una rejilla de 12 × 8 puntos del rectángulo que no tapa ninguna ventana de delante
    static func visibleFraction(of rect: CGRect, under occluders: [CGRect]) -> Double {
        guard !occluders.isEmpty else { return 1 }
        let columns = 12, rows = 8
        var uncovered = 0
        for c in 0..<columns {
            for r in 0..<rows {
                let point = CGPoint(x: rect.minX + rect.width * (CGFloat(c) + 0.5) / CGFloat(columns),
                                    y: rect.minY + rect.height * (CGFloat(r) + 0.5) / CGFloat(rows))
                if !occluders.contains(where: { $0.contains(point) }) { uncovered += 1 }
            }
        }
        return Double(uncovered) / Double(columns * rows)
    }
}
