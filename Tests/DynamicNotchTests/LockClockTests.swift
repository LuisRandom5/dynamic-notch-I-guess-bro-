import Testing
import Foundation
@testable import DynamicNotch

struct LockClockTests {
    private let evening = DateComponents(calendar: .current, year: 2026, month: 12, day: 28, hour: 19, minute: 5).date!

    /// Como la Mac: 12 horas en México, 24 en España, y sin "p. m."
    @Test func followsTheMac() {
        #expect(LockClock.formatter(locale: Locale(identifier: "es_ES@rg=mxzzzz")).string(from: evening) == "7:05")
        #expect(LockClock.formatter(locale: Locale(identifier: "en_US")).string(from: evening) == "7:05")
        #expect(LockClock.formatter(locale: Locale(identifier: "es_ES")).string(from: evening) == "19:05")
    }
}
