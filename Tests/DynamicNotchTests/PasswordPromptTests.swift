import Foundation
import Testing
@testable import DynamicNotch

@Suite struct PasswordPromptTests {
    private let start = Date(timeIntervalSince1970: 1_000)
    private func ask(_ reminder: inout PasswordPromptReminder, _ seconds: Double, showing: Bool = true, idle: Double = 600) -> Bool {
        reminder.shouldNotify(isShowing: showing, idle: idle, now: start.addingTimeInterval(seconds))
    }

    @Test func waitsThenRepeatsEveryTwoMinutes() {
        var reminder = PasswordPromptReminder()
        #expect(!ask(&reminder, 0))
        #expect(!ask(&reminder, 4))
        #expect(ask(&reminder, 5))
        #expect(!ask(&reminder, 60))
        #expect(ask(&reminder, 125))
    }

    @Test func staysQuietWhileYouAreAtTheMac() {
        var reminder = PasswordPromptReminder()
        #expect(!ask(&reminder, 0, idle: 0))
        #expect(!ask(&reminder, 30, idle: 1))
        #expect(ask(&reminder, 60, idle: 20))
    }

    @Test func stopsAndStartsOver() {
        var reminder = PasswordPromptReminder()
        let notices = stride(from: 0.0, to: 3_600, by: 5).filter { ask(&reminder, $0) }.count
        #expect(notices == PasswordPromptReminder.maxNotices)
        #expect(!ask(&reminder, 3_600, showing: false))
        #expect(!ask(&reminder, 3_601))
        #expect(ask(&reminder, 3_607))
    }
}
