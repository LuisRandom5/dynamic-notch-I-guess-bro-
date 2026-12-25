import Foundation
import Testing
@testable import DynamicNotch

@Suite struct PasswordPromptTests {
    private let start = Date(timeIntervalSince1970: 1_000)
    private func ask(_ reminder: inout AttentionReminder, _ seconds: Double, showing: Bool = true, idle: Double = 600) -> Bool {
        reminder.shouldNotify(isShowing: showing, idle: idle, now: start.addingTimeInterval(seconds))
    }

    @Test func waitsThenRepeatsEveryTwoMinutes() {
        var reminder = AttentionReminder()
        #expect(!ask(&reminder, 0))
        #expect(!ask(&reminder, 4))
        #expect(ask(&reminder, 5))
        #expect(!ask(&reminder, 60))
        #expect(ask(&reminder, 125))
    }

    @Test func staysQuietWhileYouAreAtTheMac() {
        var reminder = AttentionReminder()
        #expect(!ask(&reminder, 0, idle: 0))
        #expect(!ask(&reminder, 30, idle: 1))
        #expect(ask(&reminder, 60, idle: 20))
    }

    @Test func stopsAndStartsOver() {
        var reminder = AttentionReminder()
        let notices = stride(from: 0.0, to: 3_600, by: 5).filter { ask(&reminder, $0) }.count
        #expect(notices == AttentionReminder.maxNotices)
        #expect(!ask(&reminder, 3_600, showing: false))
        #expect(!ask(&reminder, 3_601))
        #expect(ask(&reminder, 3_607))
    }

    /// Claude: si usaste la Mac después de que preguntó, ya lo viste
    @Test func claudeStopsOnceAttended() {
        var away = AttentionReminder(endsWhenAttended: true)
        #expect(!ask(&away, 0, idle: 300))
        #expect(ask(&away, 6, idle: 306))
        #expect(!ask(&away, 60, idle: 1))
        #expect(!ask(&away, 400, idle: 340))

        // Soltar el mouse justo al llegar la pregunta no cuenta
        var leaving = AttentionReminder(endsWhenAttended: true)
        #expect(!ask(&leaving, 0, idle: 0))
        #expect(ask(&leaving, 7, idle: 6))
    }

    /// Contraseña: mover el mouse no la cancela, escribir sí; y recuerda cada minuto
    @Test func passwordOnlyWaitsWhileTyping() {
        var reminder = AttentionReminder(grace: 8, quiet: 3, repeatEvery: 60)
        #expect(!ask(&reminder, 0))
        #expect(!ask(&reminder, 9, idle: 0.5)) // escribiéndola
        #expect(ask(&reminder, 12, idle: 3.5))
        #expect(!ask(&reminder, 60))
        #expect(ask(&reminder, 72))
    }
}
