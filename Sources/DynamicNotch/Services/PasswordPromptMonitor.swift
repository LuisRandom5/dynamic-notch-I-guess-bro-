import AppKit

/// Cuándo avisar en la tele de algo que te espera en la Mac. Pura, para poder probarla.
struct AttentionReminder {
    /// Lo que puede llevar esperando antes de avisar
    var grace: TimeInterval = 5
    /// Lo que debes llevar sin tocar (el teclado, o también el mouse: lo decide quien pregunta)
    var quiet: TimeInterval = 5
    var repeatEvery: TimeInterval = 120
    static let maxNotices = 5

    /// Una ventana se ve cerrarse; de Claude no siempre se sabe cuándo le contestaste (en su propia app no avisa hasta que
    /// termina el comando). Ahí, usar la Mac después de que preguntó cuenta como atendido.
    var endsWhenAttended = false
    private var wasAttended = false

    private var shownSince: Date?
    private var lastNotice: Date?
    private var notices = 0

    /// Segundos sin tocar el teclado ni el mouse
    static var idle: TimeInterval {
        CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!)
    }

    /// Segundos sin escribir
    static var typingIdle: TimeInterval {
        CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .keyDown)
    }

    /// - idle: segundos sin tocar el teclado ni el mouse
    mutating func shouldNotify(isShowing: Bool, idle: TimeInterval, now: Date) -> Bool {
        guard isShowing else {
            wasAttended = false
            shownSince = nil
            lastNotice = nil
            notices = 0
            return false
        }
        let since = shownSince ?? now
        shownSince = since
        let waited = now.timeIntervalSince(since)
        // (2 s de margen: al llegar la pregunta puedes estar todavía soltando el mouse)
        if endsWhenAttended, waited > 2, idle < waited - 2 { wasAttended = true }
        guard !wasAttended else { return false }
        guard waited >= grace, idle >= quiet, notices < Self.maxNotices else { return false }
        if let lastNotice, now.timeIntervalSince(lastNotice) < repeatEvery { return false }
        lastNotice = now
        notices += 1
        return true
    }
}

/// La Mac espera tu contraseña (Llavero o permiso de administrador) y no la estás escribiendo: se avisa en la tele. Mover
/// el mouse no cuenta como verla: la ventana puede quedar detrás o en otro lado, y así se perdían avisos.
///
/// Esa ventana es de `SecurityAgent`, un programa de macOS que sólo existe mientras pregunta. Aquí se ve únicamente que
/// la ventana está en pantalla: ni qué app la pide ni lo que se escribe. Sin él abierto no se revisa nada.
@MainActor
final class PasswordPromptMonitor {
    static let shared = PasswordPromptMonitor()
    private static let agentBundleId = "com.apple.SecurityAgent"

    private var observation: NSKeyValueObservation?
    private var timer: Timer?
    private static let rules = AttentionReminder(grace: 2, quiet: 1, repeatEvery: 60)
    private var reminder = PasswordPromptMonitor.rules
    private var isShowing = false {
        didSet {
            guard isShowing != oldValue else { return }
            DNDLogger.log("PasswordPromptMonitor: \(isShowing ? "apareció" : "se cerró") la ventana de contraseña")
            if !isShowing { TVNotifier.shared.passwordPromptEnded() }
        }
    }

    private init() {}

    func start() {
        guard observation == nil else { return }
        // Por KVO: las notificaciones de "se abrió una app" no incluyen a los programas sin ícono en el Dock
        observation = NSWorkspace.shared.observe(\.runningApplications, options: [.initial]) { [weak self] _, _ in
            Task { @MainActor in self?.agentMayHaveChanged() }
        }
    }

    private var agentPid: pid_t? {
        NSRunningApplication.runningApplications(withBundleIdentifier: Self.agentBundleId).first?.processIdentifier
    }

    private func agentMayHaveChanged() {
        let isRunning = agentPid != nil
        if isRunning, timer == nil {
            let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
                Task { @MainActor in self?.check() }
            }
            timer.tolerance = 0.3
            RunLoop.main.add(timer, forMode: .common)
            self.timer = timer
        } else if !isRunning, timer != nil {
            timer?.invalidate()
            timer = nil
            reminder = Self.rules
            isShowing = false
        }
    }

    private func check() {
        guard let pid = agentPid else { return agentMayHaveChanged() }
        isShowing = Self.hasWindow(pid: pid)
        guard reminder.shouldNotify(isShowing: isShowing, idle: AttentionReminder.typingIdle, now: Date()) else { return }
        DNDLogger.log("PasswordPromptMonitor: la Mac espera una contraseña")
        TVNotifier.shared.announcePasswordPrompt()
    }

    private static func hasWindow(pid: pid_t) -> Bool {
        let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        return windows.contains { info in
            guard info[kCGWindowOwnerPID as String] as? pid_t == pid,
                  let dict = info[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: dict) else { return false }
            return bounds.width > 100 && bounds.height > 60
        }
    }
}
