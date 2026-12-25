import Combine
import Foundation

/// Claude Code está detenido esperándote (un permiso, una pregunta o un error) y no estás frente a la Mac: se avisa en la tele.
@MainActor
final class ClaudeAttentionMonitor {
    static let shared = ClaudeAttentionMonitor()

    private var cancellables: Set<AnyCancellable> = []
    private var timer: Timer?
    private var reminder = AttentionReminder(endsWhenAttended: true)

    private init() {}

    func start() {
        guard cancellables.isEmpty else { return }
        ClaudeActivityProvider.shared.$sessions
            .map { Self.waiting(in: $0) != nil }
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] isWaiting in self?.watch(isWaiting) }
            .store(in: &cancellables)
    }

    nonisolated static func waiting(in sessions: [String: ClaudeSessionState]) -> ClaudeSessionState? {
        sessions.values.filter { $0.phase == .waiting }.max { $0.startedAt < $1.startedAt }
    }

    private func watch(_ isWaiting: Bool) {
        timer?.invalidate()
        timer = nil
        guard isWaiting else {
            _ = reminder.shouldNotify(isShowing: false, idle: 0, now: Date())
            return
        }
        check()
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.check() }
        }
        timer.tolerance = 0.3
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func check() {
        let session = Self.waiting(in: ClaudeActivityProvider.shared.sessions)
        guard reminder.shouldNotify(isShowing: session != nil, idle: AttentionReminder.idle, now: Date()), let session else { return }
        DNDLogger.log("ClaudeAttentionMonitor: Claude espera (\(session.needs))")
        TVNotifier.shared.announceClaudeWaiting(project: session.project, needs: session.needs, reason: session.reason)
    }
}
