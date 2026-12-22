import Combine
import Foundation
import IOKit.ps

// MARK: - Ahorro de batería
// Lo que más gasta la app en reposo es preguntar una y otra vez: sobre todo leer WhatsApp Web por accesibilidad, que
// además pone a trabajar al navegador. Con batería (o en Modo de bajo consumo) esas consultas se espacian; lo que macOS
// avisa solo (música, avisos nuevos, volumen, carga) sigue llegando al instante.
public final class EnergySaver: ObservableObject {
    public static let shared = EnergySaver()

    public enum Mode: String, CaseIterable, Identifiable {
        case automatic, always, never
        public var id: String { rawValue }
        public var title: String {
            switch self {
            case .automatic: return L("Con batería")
            case .always: return L("Siempre")
            case .never: return L("Nunca")
            }
        }
    }

    private static let modeKey = "energySaverMode"

    @Published public var mode: Mode {
        didSet {
            UserDefaults.standard.set(mode.rawValue, forKey: Self.modeKey)
            refresh()
        }
    }
    /// Cambia sólo en el hilo principal
    @Published public private(set) var isActive = false
    /// Diagnóstico (POST /debug/energy): fuerza el ahorro sin tocar el ajuste ni desconectar el cargador
    var debugOverride: Bool? { didSet { refresh() } }

    private var powerSource: CFRunLoopSource?
    private var cancellable: AnyCancellable?

    private init() {
        mode = UserDefaults.standard.string(forKey: Self.modeKey).flatMap(Mode.init(rawValue:)) ?? .automatic
        isActive = Self.resolve(mode: mode, onBattery: Self.isOnBattery, lowPowerMode: ProcessInfo.processInfo.isLowPowerModeEnabled)
        // macOS avisa al conectar o quitar el cargador: aquí tampoco se pregunta
        if let source = IOPSNotificationCreateRunLoopSource({ _ in
            DispatchQueue.main.async { EnergySaver.shared.refresh() }
        }, nil)?.takeRetainedValue() {
            CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
            powerSource = source
        }
        cancellable = NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.refresh() }
    }

    static func resolve(mode: Mode, onBattery: Bool, lowPowerMode: Bool) -> Bool {
        switch mode {
        case .automatic: return onBattery || lowPowerMode
        case .always: return true
        case .never: return false
        }
    }

    static var isOnBattery: Bool {
        guard let snapshot = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let type = IOPSGetProvidingPowerSourceType(snapshot)?.takeUnretainedValue() as String? else { return false }
        return type == kIOPSBatteryPowerValue
    }

    private func refresh() {
        let active = debugOverride ?? Self.resolve(mode: mode, onBattery: Self.isOnBattery,
                                                   lowPowerMode: ProcessInfo.processInfo.isLowPowerModeEnabled)
        guard active != isActive else { return }
        isActive = active
        DNDLogger.log("EnergySaver: \(active ? "ahorro activado → consultas espaciadas" : "ahorro desactivado")")
    }
}

/// Un Timer que se espacia solo mientras el ahorro está activo. Se crea y se usa en el hilo principal.
/// La tolerancia amplia deja que macOS junte varios en un mismo despertar del procesador.
public final class PacedTimer {
    private var timer: Timer?
    private var cancellable: AnyCancellable?

    public init(every normal: TimeInterval, saving: TimeInterval, _ block: @escaping () -> Void) {
        // Emite el valor actual al suscribirse: ahí se crea el primer Timer
        cancellable = EnergySaver.shared.$isActive.removeDuplicates().sink { [weak self] active in
            guard let self else { return }
            let interval = active ? saving : normal
            self.timer?.invalidate()
            let timer = Timer(timeInterval: interval, repeats: true) { _ in block() }
            timer.tolerance = interval * 0.2
            RunLoop.main.add(timer, forMode: .common)
            self.timer = timer
        }
    }

    public func invalidate() {
        cancellable = nil
        timer?.invalidate()
        timer = nil
    }

    deinit { timer?.invalidate() }
}
