import Foundation
import Combine
import IOKit.ps

public struct BatteryStatus: Equatable {
    public var percentage: Int
    public var isCharging: Bool
    public var isPluggedIn: Bool
    
    public static let fallback = BatteryStatus(percentage: 100, isCharging: false, isPluggedIn: true)
}

public final class BatteryService: ObservableObject {
    public static let shared = BatteryService()
    
    @Published public private(set) var status: BatteryStatus = .fallback
    
    public var onPowerConnected: ((Int) -> Void)?
    public var onPowerDisconnected: (() -> Void)?
    public var onLowBattery: ((Int) -> Void)?
    /// Llegó a carga completa con el cargador conectado (una vez por conexión, como el iPhone)
    public var onFullyCharged: (() -> Void)?
    
    private var runLoopSource: CFRunLoopSource?
    private var previousPluggedIn: Bool?
    private var alertedThresholds: Set<Int> = []
    /// En esta conexión del cargador se vio cargando por debajo del 100 % y aún no se avisó de carga completa
    private var pendingFullChargeNotice = false
    
    private init() {
        refreshBatteryStatus(notifyOnChange: false)
        startMonitoring()
    }
    
    deinit {
        stopMonitoring()
    }
    
    public func refreshBatteryStatus(notifyOnChange: Bool = true) {
        guard let snapshot = IOPSCopyPowerSourcesInfo()?.takeRetainedValue() else { return }
        guard let sources = IOPSCopyPowerSourcesList(snapshot)?.takeRetainedValue() as? [CFTypeRef] else { return }
        
        for source in sources {
            guard let description = IOPSGetPowerSourceDescription(snapshot, source)?.takeUnretainedValue() as? [String: Any] else {
                continue
            }
            
            let current = description[kIOPSCurrentCapacityKey] as? Int ?? 100
            let max = description[kIOPSMaxCapacityKey] as? Int ?? 100
            let isCharging = description[kIOPSIsChargingKey] as? Bool ?? false
            let powerState = description[kIOPSPowerSourceStateKey] as? String ?? ""
            let isPluggedIn = powerState == kIOPSACPowerValue
            let isCharged = description[kIOPSIsChargedKey] as? Bool ?? false
            
            let percentage = max > 0 ? Int((Double(current) / Double(max)) * 100.0) : current
            let newStatus = BatteryStatus(percentage: percentage, isCharging: isCharging, isPluggedIn: isPluggedIn)
            
            let wasPluggedIn = self.previousPluggedIn
            self.previousPluggedIn = isPluggedIn
            self.status = newStatus
            
            if isPluggedIn || isCharging {
                alertedThresholds.removeAll()
            } else if notifyOnChange {
                // Notificación automática al cruzar umbrales críticos de batería baja (20%, 10%, 5%)
                let crossed = Self.crossedThresholds(percentage: percentage, alerted: alertedThresholds)
                if !crossed.isEmpty {
                    alertedThresholds.formUnion(crossed)
                    DispatchQueue.main.async { [weak self] in self?.onLowBattery?(percentage) }
                }
            }
            
            // Carga completa: sólo si en esta conexión se estuvo cargando (no al conectar ya lleno)
            let step = Self.fullChargeStep(pending: pendingFullChargeNotice, pluggedIn: isPluggedIn, charging: isCharging,
                                           charged: isCharged, percentage: percentage)
            pendingFullChargeNotice = step.pending
            if step.notify && notifyOnChange {
                DispatchQueue.main.async { [weak self] in self?.onFullyCharged?() }
            }

            if notifyOnChange, let wasPluggedIn = wasPluggedIn {
                if !wasPluggedIn && isPluggedIn {
                    // Charger just connected (MagSafe snap!)
                    DispatchQueue.main.async { [weak self] in
                        self?.onPowerConnected?(percentage)
                    }
                } else if wasPluggedIn && !isPluggedIn {
                    DispatchQueue.main.async { [weak self] in
                        self?.onPowerDisconnected?()
                    }
                }
            }
            break
        }
    }
    
    /// Los que acaba de cruzar. Todos juntos: si la Mac despierta en 4 %, es un solo aviso y no tres seguidos.
    static func crossedThresholds(percentage: Int, alerted: Set<Int>) -> Set<Int> {
        Set([20, 10, 5].filter { percentage <= $0 }).subtracting(alerted)
    }

    /// Regla pura del aviso de carga completa (una vez por conexión, y sólo si se vio cargando por debajo del 100 %)
    static func fullChargeStep(pending: Bool, pluggedIn: Bool, charging: Bool, charged: Bool,
                               percentage: Int) -> (pending: Bool, notify: Bool) {
        if !pluggedIn { return (false, false) }
        if charging && percentage < 100 { return (true, false) }
        if pending && (charged || percentage >= 100) { return (false, true) }
        return (pending, false)
    }

    private func startMonitoring() {
        let callback: IOPowerSourceCallbackType = { _ in
            BatteryService.shared.refreshBatteryStatus(notifyOnChange: true)
        }
        
        let source = IOPSNotificationCreateRunLoopSource(callback, nil)?.takeRetainedValue()
        self.runLoopSource = source
        if let source = source {
            CFRunLoopAddSource(CFRunLoopGetCurrent(), source, .defaultMode)
        }
    }
    
    private func stopMonitoring() {
        if let source = runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetCurrent(), source, .defaultMode)
            self.runLoopSource = nil
        }
    }
}
