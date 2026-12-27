import Combine
import SwiftUI

/// Avisos de la casa en la isla (los datos los trae HomeStore):
/// - Lavadora en un ciclo: bolita con el anillo de progreso y lo que le falta.
/// - Al terminar: "La ropa está lista" (con sonido); si en 15 min nadie abrió la puerta, lo recuerda una vez.
/// - Error de la lavadora, puerta del refri abierta, o el refri/congelador calientes por un rato.
/// Cada alerta también sale en la tele si está activado (TVNotifier).
/// Mientras la mini app Casa está abierta, las bolitas se reabsorben (Casa ya muestra lo mismo) y vuelven a brotar
/// al cerrarla.
@MainActor
public final class HomeActivityProvider: ObservableObject {
    public static let shared = HomeActivityProvider()
    public static let washerActivityId = "home_washer"
    public static let fridgeActivityId = "home_fridge"
    /// Falta detergente o suavizante: aparte, porque la lavada sigue y tiene su propia bolita
    public static let supplyActivityId = "home_washer_supply"
    /// El mismo error no se repite antes de esto (si va y viene), ni la falta de suavizante antes de esto otro
    static let problemRepeatDelay: TimeInterval = 10 * 60
    static let supplyRepeatDelay: TimeInterval = 12 * 60 * 60
    /// La bolita del depósito se va sola
    static let supplyVisibleTime: TimeInterval = 10 * 60

    /// Cuánto esperar con la ropa adentro antes de recordarlo
    static let unloadReminderDelay: TimeInterval = 15 * 60
    /// Pasado esto se deja de esperar a que la saquen
    nonisolated static let unloadGiveUp: TimeInterval = 2 * 60 * 60
    /// Refri ≥ 10 °C o congelador ≥ −8 °C durante este tiempo
    static let warmAlertDelay: TimeInterval = 15 * 60
    static let fridgeWarmLimit = 10
    /// En uso normal el refri sube y baja solo (el BCD-668 va de 8° a 11° cada 2 h y pasa hasta 75 min en 10° o más):
    /// entre 10° y 12° sólo cuenta si no baja en 2 h; desde 13° bastan los 15 min
    static let fridgeWarmDelay: TimeInterval = 2 * 60 * 60
    static let fridgeHotLimit = 13
    static let warmRepeatDelay: TimeInterval = 12 * 60 * 60
    static let freezerWarmLimit = -8

    @Published public var washerActivityEnabled: Bool = UserDefaults.standard.object(forKey: "homeWasherActivityEnabled") as? Bool ?? true {
        didSet {
            UserDefaults.standard.set(washerActivityEnabled, forKey: "homeWasherActivityEnabled")
            if !washerActivityEnabled { endWasher() }
        }
    }
    @Published public var fridgeAlertsEnabled: Bool = UserDefaults.standard.object(forKey: "homeFridgeAlertsEnabled") as? Bool ?? true {
        didSet {
            UserDefaults.standard.set(fridgeAlertsEnabled, forKey: "homeFridgeAlertsEnabled")
            if !fridgeAlertsEnabled { endFridge() }
        }
    }

    /// Terminó y la ropa sigue adentro (para preguntar más seguido mientras tanto)
    private var finishedAt: Date?
    private var remindedUnload = false
    /// Terminó ya con la puerta sin seguro: verla "abierta" después no dice nada
    private var doorFreeAtFinish = false
    /// Aunque la lavadora se apague sola a los 2 min, el aviso se queda este rato en la isla
    nonisolated static let finishedMinimumTime: TimeInterval = 10 * 60
    private var fridgeWarmSince: Date?
    private var fridgeHotSince: Date?
    private var lastWarmAlertAt: Date?
    private var freezerWarmSince: Date?
    private var alertedFridgeWarm = false
    private var fridgeShowing = false
    private var lastProblem: (key: String, at: Date)?
    private var lastSupply: (key: String, at: Date)?
    private var supplyShowing = false
    /// Desde cuándo se ve la puerta abierta (sin alarma todavía)
    private var doorOpenSince: Date?
    /// Puerta abierta este tiempo = como si pitara (el refri pita al minuto, más o menos)
    static let doorOpenAlertDelay: TimeInterval = 60

    /// HomeStore pregunta más seguido mientras hay algo que vigilar de cerca
    public var wantsFastPolling: Bool { finishedAt != nil }

    /// Lo que se quitó de la isla mientras Casa está abierta, para regresarlo al cerrarla
    private var hiddenWhileCasaOpen: [String: LiveActivity] = [:]
    private var cancellables = Set<AnyCancellable>()

    private init() {
        AppState.shared.$activeMiniAppOverlay
            .combineLatest(AppState.shared.$mode)
            .map { overlay, mode in overlay == .home && mode == .expanded }
            .removeDuplicates()
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] isOpen in self?.casaVisibilityChanged(isOpen) }
            .store(in: &cancellables)
    }

    private var isCasaOpen: Bool {
        AppState.shared.activeMiniAppOverlay == .home && AppState.shared.mode == .expanded
    }

    private func casaVisibilityChanged(_ isOpen: Bool) {
        let center = ActivityCenter.shared
        if isOpen {
            for id in [Self.washerActivityId, Self.fridgeActivityId, Self.supplyActivityId] {
                guard let activity = center.activeActivities.first(where: { $0.id == id }) else { continue }
                hiddenWhileCasaOpen[id] = activity
                center.end(id: id, dismissAfter: 0)
            }
        } else {
            let hidden = hiddenWhileCasaOpen
            hiddenWhileCasaOpen = [:]
            for activity in hidden.values { center.publish(activity) }
        }
    }

    /// Publica en la isla, salvo con Casa abierta: ahí se guarda para cuando la cierren (y una alerta sólo suena)
    private func present(_ activity: LiveActivity) {
        guard isCasaOpen else {
            hiddenWhileCasaOpen[activity.id] = nil
            ActivityCenter.shared.publish(activity)
            return
        }
        if activity.alert?.sound == true, AppState.shared.liveActivityAlertSound {
            NSSound(named: "Tink")?.play()
        }
        var quiet = activity
        quiet.alert = nil
        hiddenWhileCasaOpen[activity.id] = quiet
        if ActivityCenter.shared.activeActivities.contains(where: { $0.id == activity.id }) {
            ActivityCenter.shared.end(id: activity.id, dismissAfter: 0)
        }
    }

    func update(previous: HomeSnapshot, current: HomeSnapshot) {
        // Mientras se prueba un aviso simulado, los datos reales esperan (si no, lo taparían a los 30 s)
        guard simulationEndsAt.map({ Date() >= $0 }) ?? true else { return }
        updateWasher(previous: previous.washers.first, current: current.washers.first)
        updateFridge(current.fridges.first)
    }

    // MARK: - Lavadora

    private func updateWasher(previous: WasherStatus?, current: WasherStatus?) {
        guard washerActivityEnabled, let current else {
            if current == nil { endWasher() }
            return
        }
        let wasActive = previous?.isCycleActive ?? false
        updateSupply(current)

        if current.hasError && current.isOnline {
            // Si lo que falta es detergente o suavizante, ya lo avisó updateSupply
            if let problem = current.problem, problem != current.supply, problem != previous?.problem {
                let repeated = lastProblem.map { $0.key == problem.key && Date().timeIntervalSince($0.at) < Self.problemRepeatDelay } ?? false
                if !repeated { lastProblem = (problem.key, Date()) }
                publishProblem(current, problem, alert: !repeated)
            }
            return
        }

        if current.isCycleActive {
            finishedAt = nil
            remindedUnload = false
            publishWasher(current, headline: current.statusTitle, tint: DesignTokens.blue, symbol: current.phase.symbol, alert: false)
            return
        }

        // Acaba de terminar: el último dato decía que le faltaba poco (si lo cancelaron a la mitad, no se avisa)
        if wasActive, current.isOnline, let previous, current.phase == .finished || previous.remainingMinutes <= 5 {
            finishedAt = Date()
            remindedUnload = false
            doorFreeAtFinish = current.isDoorOpen
            DNDLogger.log("Casa: la lavadora terminó")
            publishFinished(current, alert: true)
            return
        }

        guard let finishedAt else {
            endWasher()
            return
        }
        let waited = Date().timeIntervalSince(finishedAt)
        let wasOpened = current.isOnline && current.isDoorOpen && !doorFreeAtFinish
        if Self.finishIsOver(wasOpened: wasOpened, isRunning: current.isOnline && current.machine != .off, waited: waited) {
            // Ya la sacaron (o ya pasó mucho): el resumen se va solo
            self.finishedAt = nil
            ActivityCenter.shared.end(id: Self.washerActivityId, dismissAfter: wasOpened ? 4 : 0)
        } else if waited >= Self.unloadReminderDelay && !remindedUnload && !current.isDoorOpen {
            remindedUnload = true
            DNDLogger.log("Casa: la ropa sigue adentro, recordando")
            publishFinished(current, alert: true, reminder: true)
        }
    }

    /// ¿Ya no hace falta el "La ropa está lista"? `wasOpened`: la puerta tenía seguro al terminar y ya no
    nonisolated static func finishIsOver(wasOpened: Bool, isRunning: Bool, waited: TimeInterval) -> Bool {
        wasOpened || waited > unloadGiveUp || (!isRunning && waited > finishedMinimumTime)
    }

    private func publishProblem(_ washer: WasherStatus, _ problem: WasherProblem, alert: Bool) {
        publishWasher(washer, headline: problem.title, detail: problem.advice, tint: DesignTokens.red,
                      symbol: "exclamationmark.triangle.fill", alert: alert)
    }

    private func updateSupply(_ washer: WasherStatus) {
        let now = Date()
        guard washer.isOnline, let supply = washer.supply else {
            endSupply()
            return
        }
        if let lastSupply, lastSupply.key == supply.key, now.timeIntervalSince(lastSupply.at) < Self.supplyRepeatDelay {
            if now.timeIntervalSince(lastSupply.at) > Self.supplyVisibleTime { endSupply() }
            return
        }
        lastSupply = (supply.key, now)
        publishSupply(supply)
    }

    private func publishSupply(_ supply: WasherProblem) {
        supplyShowing = true
        publishHomeAlert(id: Self.supplyActivityId, title: supply.title, subtitle: supply.advice, symbol: "drop.fill",
                         trailing: "washer.fill", tint: DesignTokens.orange, alert: true) {
            AppState.shared.openWithMiniApp(.home)
        }
        TVNotifier.shared.notify(.init(title: supply.title, message: supply.advice, symbol: "drop.fill",
                                       tint: DesignTokens.orange), isTest: isSimulating)
    }

    private func endSupply() {
        hiddenWhileCasaOpen[Self.supplyActivityId] = nil
        guard supplyShowing else { return }
        supplyShowing = false
        ActivityCenter.shared.end(id: Self.supplyActivityId, dismissAfter: 0)
    }

    /// `detail`: lo que hay que hacer, en vez del programa y el tiempo
    private func publishWasher(_ washer: WasherStatus, headline: String, detail advice: String? = nil, tint: Color, symbol: String, alert: Bool) {
        let remaining = washer.remainingMinutes
        let detail = advice ?? [washer.program, remaining > 0 ? Self.minutesText(remaining) : nil].compactMap { $0 }.joined(separator: " · ")
        let endTime = remaining > 0 ? Date().addingTimeInterval(TimeInterval(remaining * 60)) : nil
        var activity = LiveActivity(
            id: Self.washerActivityId,
            priority: alert ? ActivityRelevance.notification : ActivityRelevance.backgroundTask,
            style: .pill,
            title: headline,
            subtitle: detail.isEmpty ? washer.name : detail,
            progress: washer.progress,
            leading: AnyView(
                Image(systemName: symbol)
                    .font(.system(size: 12, weight: .bold))
                    .foregroundColor(tint)
            ),
            trailing: AnyView(
                Text(remaining > 0 ? Self.minutesText(remaining) : headline)
                    .font(.system(size: 12.5, weight: .semibold))
                    .monospacedDigit()
                    .foregroundColor(tint)
                    .fixedSize()
            ),
            bolitaVariant: .progressRing(progress: washer.progress, strokeColor: tint, iconName: symbol,
                                         shortText: remaining > 0 ? "\(remaining)" : nil),
            tint: tint,
            isUrgent: alert && washer.hasError,
            onTap: { AppState.shared.openWithMiniApp(.home) }
        )
        activity.expandedView = AnyView(
            IslandExpandedTemplate {
                Image(systemName: symbol)
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(tint)
            } trailing: {
                Text(remaining > 0 ? Self.minutesText(remaining) : "")
                    .font(.system(size: 15, weight: .semibold, design: .rounded).monospacedDigit())
                    .foregroundStyle(tint)
                    .fixedSize()
            } center: {
                VStack(spacing: 2) {
                    Text(headline)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Text(advice ?? [washer.program, washer.temperature, washer.spin].compactMap { $0 }.joined(separator: " · "))
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.white.opacity(0.62))
                        .lineLimit(1)
                }
            } bottom: {
                VStack(spacing: 5) {
                    ProgressView(value: washer.progress)
                        .progressViewStyle(.linear)
                        .tint(tint)
                    if let endTime {
                        Text(String(format: L("Termina a las %@"), endTime.formatted(date: .omitted, time: .shortened)))
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.white.opacity(0.55))
                    }
                }
            }
        )
        // Siempre bolita: la alerta la expande y regresa a bolita (como el calendario). Antes nacía en el notch y
        // a la siguiente consulta se volvía bolita: tres cambios de forma en un minuto
        activity.prefersBubble = true
        // Sin noticias en 6 min (tres consultas perdidas): se atenúa
        activity.staleDate = Date().addingTimeInterval(6 * 60)
        if alert {
            activity.alert = ActivityAlertConfiguration(sound: true, soundWhenBusy: true)
            TVNotifier.shared.notify(.init(title: headline, message: detail,
                                           symbol: "exclamationmark.triangle.fill", tint: DesignTokens.red), isTest: isSimulating)
        }
        present(activity)
    }

    private func publishFinished(_ washer: WasherStatus, alert: Bool, reminder: Bool = false) {
        let tint = DesignTokens.green
        let title = reminder ? L("La ropa sigue en la lavadora") : L("La ropa está lista")
        let subtitle = reminder ? L("Sácala para que no se arrugue") : (washer.program ?? washer.name)
        var activity = LiveActivity(
            id: Self.washerActivityId,
            priority: alert ? ActivityRelevance.notification : ActivityRelevance.backgroundTask,
            style: .pill,
            title: title,
            subtitle: subtitle,
            progress: 1,
            leading: AnyView(
                Image(systemName: "washer.fill")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundColor(tint)
            ),
            trailing: AnyView(
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundColor(tint)
            ),
            bolitaVariant: .progressRing(progress: 1, strokeColor: tint, iconName: "checkmark"),
            tint: tint,
            onTap: { AppState.shared.openWithMiniApp(.home) }
        )
        activity.expandedView = AnyView(
            IslandExpandedTemplate {
                Image(systemName: "washer.fill")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(tint)
            } trailing: {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(tint)
            } center: {
                VStack(spacing: 2) {
                    Text(title)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Text(subtitle)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.white.opacity(0.62))
                        .lineLimit(1)
                }
            } bottom: {
                EmptyView()
            }
        )
        // Bolita verde hasta que abran la puerta; la alerta la expande un momento
        activity.prefersBubble = true
        if alert {
            activity.alert = ActivityAlertConfiguration(sound: true, soundWhenBusy: true)
            // 30 s: es el aviso que más importa ver
            TVNotifier.shared.notify(.init(title: title, message: subtitle, symbol: "washer.fill", tint: DesignTokens.green,
                                           duration: 30), isTest: isSimulating)
        }
        present(activity)
    }

    private func endWasher() {
        finishedAt = nil
        if !washerActivityEnabled { endSupply() }
        hiddenWhileCasaOpen[Self.washerActivityId] = nil
        guard ActivityCenter.shared.activeActivities.contains(where: { $0.id == Self.washerActivityId }) else { return }
        ActivityCenter.shared.end(id: Self.washerActivityId, dismissAfter: 0)
    }

    // MARK: - Refri

    private func updateFridge(_ fridge: FridgeStatus?) {
        guard fridgeAlertsEnabled, let fridge, fridge.isOnline else {
            endFridge()
            return
        }
        let now = Date()
        if let actual = fridge.fridgeActual, actual >= Self.fridgeWarmLimit {
            fridgeWarmSince = fridgeWarmSince ?? now
        } else {
            fridgeWarmSince = nil
        }
        fridgeHotSince = (fridge.fridgeActual ?? -99) >= Self.fridgeHotLimit ? (fridgeHotSince ?? now) : nil
        if let actual = fridge.freezerActual, actual >= Self.freezerWarmLimit {
            freezerWarmSince = freezerWarmSince ?? now
        } else {
            freezerWarmSince = nil
        }
        let fridgeWarm = (fridgeWarmSince.map { now.timeIntervalSince($0) >= Self.fridgeWarmDelay } ?? false)
            || (fridgeHotSince.map { now.timeIntervalSince($0) >= Self.warmAlertDelay } ?? false)
        let freezerWarm = freezerWarmSince.map { now.timeIntervalSince($0) >= Self.warmAlertDelay } ?? false
        if fridge.isDoorOpen {
            doorOpenSince = doorOpenSince ?? now
        } else {
            doorOpenSince = nil
        }
        // Pitando, o abierta en dos consultas seguidas con un minuto de diferencia
        let doorLeftOpen = fridge.isDoorAlarm
            || (doorOpenSince.map { now.timeIntervalSince($0) >= Self.doorOpenAlertDelay - 5 } ?? false)

        if doorLeftOpen {
            let freezerOnly = (fridge.isFreezerDoorAlarm || fridge.isFreezerDoorOpen)
                && !(fridge.isFridgeDoorAlarm || fridge.isFridgeDoorOpen)
            let title = freezerOnly
                ? L("La puerta del congelador está abierta")
                : L("La puerta del refri está abierta")
            publishFridge(title: title, subtitle: fridge.name, symbol: "door.left.hand.open", tint: DesignTokens.orange,
                          alert: !fridgeShowing)
        } else if fridgeWarm || freezerWarm {
            // Ya se avisó hace poco: no se repite en cada subida
            if !alertedFridgeWarm, let lastWarmAlertAt, now.timeIntervalSince(lastWarmAlertAt) < Self.warmRepeatDelay {
                endFridge()
                return
            }
            if !alertedFridgeWarm { lastWarmAlertAt = now }
            let title = freezerWarm && !fridgeWarm
                ? String(format: L("El congelador está a %d°"), fridge.freezerActual ?? 0)
                : String(format: L("El refri está a %d°"), fridge.fridgeActual ?? 0)
            publishFridge(title: title, subtitle: Self.warmAdvice(fridge), symbol: "thermometer.high",
                          tint: DesignTokens.red, alert: !alertedFridgeWarm)
            alertedFridgeWarm = true
        } else {
            alertedFridgeWarm = false
            endFridge()
        }
    }

    /// El refri dice si sus puertas están cerradas: no se manda a revisarlas en balde
    static func warmAdvice(_ fridge: FridgeStatus) -> String {
        fridge.eco ? L("La puerta está cerrada; prueba quitar el modo Eco") : L("La puerta está cerrada; prueba bajar la temperatura")
    }

    private func publishFridge(title: String, subtitle: String, symbol: String, tint: Color, alert: Bool) {
        fridgeShowing = true
        publishHomeAlert(id: Self.fridgeActivityId, title: title, subtitle: subtitle, symbol: symbol,
                         trailing: "refrigerator.fill", tint: tint, alert: alert) {
            HomeStore.shared.showsFridgeControls = true
            AppState.shared.openWithMiniApp(.home)
        }
        if alert {
            let isWarm = symbol == "thermometer.high"
            TVNotifier.shared.notify(.init(title: title,
                                           message: isWarm ? subtitle : L("Ciérrala para que no se pierda el frío"),
                                           symbol: isWarm ? "thermometer.high" : "refrigerator.fill", tint: tint),
                                       isTest: isSimulating)
        }
    }

    /// Un aviso de un aparato: bolita con su ícono que se expande un momento con el título y qué hacer
    private func publishHomeAlert(id: String, title: String, subtitle: String, symbol: String, trailing: String,
                                  tint: Color, alert: Bool, onTap: @escaping () -> Void) {
        var activity = LiveActivity(
            id: id,
            priority: ActivityRelevance.notification,
            style: .pill,
            title: title,
            subtitle: subtitle,
            leading: AnyView(
                Image(systemName: symbol)
                    .font(.system(size: 12, weight: .bold))
                    .foregroundColor(tint)
            ),
            trailing: AnyView(
                Image(systemName: trailing)
                    .font(.system(size: 12, weight: .bold))
                    .foregroundColor(tint)
            ),
            bolitaVariant: .color(bgColor: tint.opacity(0.22), fgColor: tint, iconName: trailing),
            tint: tint,
            onTap: onTap
        )
        activity.expandedView = AnyView(
            IslandExpandedTemplate {
                Image(systemName: symbol)
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(tint)
            } trailing: {
                Image(systemName: trailing)
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(tint)
            } center: {
                VStack(spacing: 2) {
                    Text(title)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Text(subtitle)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.white.opacity(0.62))
                        .lineLimit(1)
                }
            } bottom: {
                EmptyView()
            }
        )
        activity.prefersBubble = true
        if alert {
            activity.alert = ActivityAlertConfiguration(sound: true, soundWhenBusy: true)
        }
        present(activity)
    }

    private func endFridge() {
        hiddenWhileCasaOpen[Self.fridgeActivityId] = nil
        guard fridgeShowing else { return }
        fridgeShowing = false
        ActivityCenter.shared.end(id: Self.fridgeActivityId, dismissAfter: 0)
    }

    // MARK: - Pruebas (panel de pruebas y testHomeFridgeDoor)

    /// Cada aviso de Casa, para verlo sin esperar a que pase de verdad
    public enum Simulation: String, CaseIterable, Identifiable {
        case washing, finished, reminder, noWater, softener, fault, fridgeDoor, fridgeWarm
        public var id: String { rawValue }
        public var title: String {
            switch self {
            case .washing: return "Lavando (bolita)"
            case .finished: return "La ropa está lista"
            case .reminder: return "La ropa sigue adentro"
            case .noWater: return "Lavadora sin agua"
            case .softener: return "Falta suavizante"
            case .fault: return "Falla de la lavadora (F05)"
            case .fridgeDoor: return "Puerta del refri abierta"
            case .fridgeWarm: return "Refri caliente"
            }
        }
        public var symbol: String {
            switch self {
            case .washing: return "washer.fill"
            case .finished, .reminder: return "checkmark.circle.fill"
            case .noWater, .fault: return "exclamationmark.triangle.fill"
            case .softener: return "drop.fill"
            case .fridgeDoor: return "door.left.hand.open"
            case .fridgeWarm: return "thermometer.high"
            }
        }
    }

    /// Hasta cuándo manda la simulación sobre los datos reales
    private var simulationEndsAt: Date?
    private var isSimulating: Bool { simulationEndsAt.map { Date() < $0 } ?? false }
    static let simulationDuration: TimeInterval = 45

    private static func sampleWasher(_ status: [String: String] = [:]) -> WasherStatus {
        WasherStatus(name: L("Lavadora"), model: "", isOnline: true, status: [
            "machine_status": "2", "Current_program_phase": "4", "Selected_program_ID": "7",
            "Selected_program_remaining_time_in_minutes": "24", "Selected_program_total_time_in_minutes": "130",
            "temperature": "4", "Spin_speed_rpm": "10", "Door_status": "3", "error_code": "0",
        ].merging(status) { _, new in new })
    }

    /// Muestra el aviso en la isla y, si está activado, en la tele. A los 45 s regresa lo real.
    public func simulate(_ simulation: Simulation) {
        simulationEndsAt = Date().addingTimeInterval(Self.simulationDuration)
        // Que cada toque se vea expandido (normalmente hay 30 s entre alertas de la misma actividad)
        ActivityCenter.shared.lastAlertAt[Self.washerActivityId] = nil
        ActivityCenter.shared.lastAlertAt[Self.fridgeActivityId] = nil
        switch simulation {
        case .washing:
            let washer = Self.sampleWasher()
            publishWasher(washer, headline: washer.statusTitle, tint: DesignTokens.blue, symbol: washer.phase.symbol, alert: false)
        case .finished:
            finishedAt = Date()
            publishFinished(Self.sampleWasher(["Current_program_phase": "10", "machine_status": "1"]), alert: true)
        case .reminder:
            finishedAt = Date().addingTimeInterval(-Self.unloadReminderDelay)
            publishFinished(Self.sampleWasher(["Current_program_phase": "10", "machine_status": "1"]), alert: true, reminder: true)
        case .noWater, .fault:
            let washer = Self.sampleWasher(["error_code": simulation == .noWater ? "1" : "5", "machine_status": "4"])
            if let problem = washer.problem { publishProblem(washer, problem, alert: true) }
        case .softener:
            ActivityCenter.shared.lastAlertAt[Self.supplyActivityId] = nil
            if let supply = WasherProblem.supply(detergent: false, softener: true) { publishSupply(supply) }
        case .fridgeDoor:
            fridgeShowing = false
            updateFridge(FridgeStatus(name: L("Refri"), model: "", isOnline: true,
                                      status: ["refr_room_open": "1", "open_the_door_alarm": "1"]))
        case .fridgeWarm:
            fridgeShowing = false
            alertedFridgeWarm = false
            lastWarmAlertAt = nil
            fridgeWarmSince = Date().addingTimeInterval(-Self.fridgeWarmDelay)
            updateFridge(FridgeStatus(name: L("Refri"), model: "", isOnline: true,
                                      status: ["refrigerator_temperature": "4", "refrigerator_real_temperature": "11"]))
        }
        let ends = simulationEndsAt
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.simulationDuration) { [weak self] in
            guard let self, self.simulationEndsAt == ends else { return }
            self.endSimulation()
        }
    }

    /// Quita lo simulado y vuelve a mostrar lo real
    public func endSimulation() {
        simulationEndsAt = nil
        finishedAt = nil
        fridgeWarmSince = nil
        lastWarmAlertAt = nil
        endWasher()
        endSupply()
        endFridge()
        update(previous: HomeSnapshot(), current: HomeStore.shared.snapshot)
    }

    /// El aviso de la tele de cada prueba (sin tocar la isla)
    public static func tvNotice(for simulation: Simulation) -> TVNotifier.Notice {
        switch simulation {
        case .washing:
            return .init(title: L("Lavando"), message: L("Algodón · faltan 24 min"), symbol: "washer.fill", tint: DesignTokens.blue)
        case .finished:
            return .init(title: L("La ropa está lista"), message: L("Algodón"), symbol: "washer.fill", tint: DesignTokens.green)
        case .reminder:
            return .init(title: L("La ropa sigue en la lavadora"), message: L("Sácala para que no se arrugue"),
                         symbol: "washer.fill", tint: DesignTokens.green)
        case .noWater, .fault:
            let problem = WasherProblem.error(code: simulation == .noWater ? 1 : 5)
            return .init(title: problem.title, message: problem.advice, symbol: "exclamationmark.triangle.fill", tint: DesignTokens.red)
        case .softener:
            let supply = WasherProblem.supply(detergent: false, softener: true)!
            return .init(title: supply.title, message: supply.advice, symbol: "drop.fill", tint: DesignTokens.orange)
        case .fridgeDoor:
            return .init(title: L("La puerta del refri está abierta"), message: L("Ciérrala para que no se pierda el frío"),
                         symbol: "refrigerator.fill", tint: DesignTokens.orange)
        case .fridgeWarm:
            return .init(title: String(format: L("El refri está a %d°"), 11), message: L("La puerta está cerrada; prueba bajar la temperatura"),
                         symbol: "thermometer.high", tint: DesignTokens.red)
        }
    }

    static func minutesText(_ minutes: Int) -> String {
        minutes >= 60 ? String(format: "%d h %02d min", minutes / 60, minutes % 60) : "\(minutes) min"
    }
}
