import AppKit
import Combine

public final class ScreenService: ObservableObject {
    public static let shared = ScreenService()
    
    @Published public private(set) var currentGeometry: NotchGeometry = .fallback
    @Published public private(set) var targetScreen: NSScreen?
    /// Superficie actual (notch físico o isla); `currentGeometry` es el nombre histórico
    public var surface: SurfaceGeometry { currentGeometry }
    
    private var cancellables = Set<AnyCancellable>()
    
    private init() {
        updateScreenGeometry()
        
        NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .sink { [weak self] _ in
                self?.updateScreenGeometry()
            }
            .store(in: &cancellables)
    }
    
    /// Una que no elige pantalla: sólo guarda la forma de la isla gemela para las vistas que la dibujan (TwinIslands)
    init(fixed geometry: SurfaceGeometry) {
        currentGeometry = geometry
    }

    func fix(_ geometry: SurfaceGeometry) {
        if geometry != currentGeometry { currentGeometry = geometry }
    }

    /// Con algo abierto la isla no se va detrás del cursor (sólo en `.everywhere`)
    var isBusy: () -> Bool = { false }

    /// Cómo es la isla en esa pantalla
    static func surface(at index: Int, screens: [NSScreen]) -> SurfaceGeometry { resolve(screens, placement: .everywhere, main: index, cursor: index).geometry }

    private static func resolve(_ screens: [NSScreen], placement: SurfaceGeometry.ScreenPlacement, main: Int?, cursor: Int?, monitor: Int? = nil) -> (geometry: SurfaceGeometry, screenIndex: Int?) {
        // Preferencias leídas de UserDefaults (no de AppState: ambos singletons se crean al arrancar)
        let defaults = UserDefaults.standard
        let style = SurfaceGeometry.IslandStyle(rawValue: defaults.string(forKey: "islandStyle") ?? "") ?? .floating
        let sizeMode = defaults.string(forKey: "islandSizeMode") ?? "menuBar"
        // Separación elegida por el usuario (Ajustes); < 0 = automática, como el iPhone
        let customInset = defaults.object(forKey: "islandTopInset") as? Double ?? -1
        // Diagnóstico (/debug/island): tratar todas las pantallas como si no tuvieran notch
        let ignoreNotch = defaults.bool(forKey: "debugIslandIgnoreNotch")
        return SurfaceGeometry.resolve(
            screens: screens.map { ($0.frame, ignoreNotch ? nil : $0.auxiliaryTopLeftArea, ignoreNotch ? nil : $0.auxiliaryTopRightArea) },
            placement: placement,
            mainIndex: main,
            cursorIndex: cursor,
            monitorIndex: monitor,
            islandStyle: style,
            islandMetrics: { index in
                let metrics = Self.islandMetrics(index: index, screens: screens, sizeMode: sizeMode)
                return customInset >= 0 ? (metrics.size, CGFloat(customInset)) : metrics
            }
        )
    }

    /// Seguir al cursor: se revisa en qué pantalla está cada tercio de segundo (sólo con esa preferencia)
    private var cursorTimer: Timer?
    private var lastCursorScreenIndex: Int?

    /// Las pantallas de la última vez y el monitor al que se va la isla
    private var displays: Set<CGDirectDisplayID> = []
    private var monitor: CGDirectDisplayID?

    private static func displayId(_ screen: NSScreen) -> CGDirectDisplayID {
        screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID ?? 0
    }

    /// Lo elegido en Ajustes; de fábrica, el monitor que conectes. Antes lo de fábrica era el notch y quedaba guardado sin que
    /// nadie lo eligiera: se cambia una sola vez.
    static var savedPlacement: SurfaceGeometry.ScreenPlacement {
        let defaults = UserDefaults.standard, migrated = "islandGoesToTheMonitor"
        let saved = SurfaceGeometry.ScreenPlacement(rawValue: defaults.string(forKey: "islandScreenPlacement") ?? "")
        guard !defaults.bool(forKey: migrated) else { return saved ?? .withoutNotch }
        defaults.set(true, forKey: migrated)
        guard saved == nil || saved == .automatic else { return saved ?? .withoutNotch }
        defaults.set(SurfaceGeometry.ScreenPlacement.withoutNotch.rawValue, forKey: "islandScreenPlacement")
        return .withoutNotch
    }

    public func updateScreenGeometry() {
        let placement = Self.savedPlacement
        let screens = NSScreen.screens
        let ids = screens.map(Self.displayId)
        monitor = SurfaceGeometry.newestMonitor(ids.map { ($0, CGDisplayIsBuiltin($0) != 0) }, before: displays, current: monitor)
        displays = Set(ids)
        let main = NSScreen.main ?? screens.first
        var cursorIndex = Self.screenIndex(containing: NSEvent.mouseLocation, in: screens)
        if placement == .everywhere, isBusy(), let here = targetScreen.flatMap({ target in screens.firstIndex { $0 == target } }) { cursorIndex = here }
        lastCursorScreenIndex = cursorIndex
        let resolved = Self.resolve(screens, placement: placement, main: main.flatMap { m in screens.firstIndex(where: { $0 == m }) }, cursor: cursorIndex,
                                    monitor: monitor.flatMap(ids.firstIndex(of:)))
        let screen = resolved.screenIndex.map { screens[$0] } ?? main
        if screen != targetScreen { self.targetScreen = screen }
        if resolved.geometry != currentGeometry { self.currentGeometry = resolved.geometry }
        updateCursorFollowing(enabled: (placement == .followCursor || placement == .everywhere) && screens.count > 1)
    }

    /// "Barra de menús" (por defecto): la isla cabe en la barra y no tapa ventanas; "iPhone": 126 × 32
    private static func islandMetrics(index: Int, screens: [NSScreen], sizeMode: String) -> (size: CGSize, topInset: CGFloat) {
        guard sizeMode != "iphone", screens.indices.contains(index) else {
            return (SurfaceGeometry.floatingIslandSize, SurfaceGeometry.floatingIslandTopInset)
        }
        let screen = screens[index]
        return SurfaceGeometry.menuBarIslandMetrics(menuBarHeight: screen.frame.maxY - screen.visibleFrame.maxY)
    }

    private static func screenIndex(containing point: NSPoint, in screens: [NSScreen]) -> Int? {
        screens.firstIndex { $0.frame.contains(point) }
    }

    private func updateCursorFollowing(enabled: Bool) {
        guard enabled != (cursorTimer != nil) else { return }
        if enabled {
            let timer = Timer(timeInterval: 0.3, repeats: true) { [weak self] _ in
                guard let self = self else { return }
                let index = Self.screenIndex(containing: NSEvent.mouseLocation, in: NSScreen.screens)
                if let index, index != self.lastCursorScreenIndex {
                    self.updateScreenGeometry()
                }
            }
            timer.tolerance = 0.1
            RunLoop.main.add(timer, forMode: .common)
            cursorTimer = timer
        } else {
            cursorTimer?.invalidate()
            cursorTimer = nil
        }
    }
}
