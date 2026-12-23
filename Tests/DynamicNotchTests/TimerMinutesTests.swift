import Testing
@testable import DynamicNotch

@Suite struct TimerMinutesTests {
    @Test func stepsGrowWithTheDuration() {
        #expect(TimerMinutes.step(5, up: true) == 6 && TimerMinutes.step(5, up: false) == 4)
        #expect(TimerMinutes.step(9, up: true) == 10 && TimerMinutes.step(10, up: false) == 9)
        #expect(TimerMinutes.step(10, up: true) == 15 && TimerMinutes.step(15, up: false) == 10)
        #expect(TimerMinutes.step(60, up: true) == 75 && TimerMinutes.step(60, up: false) == 55)
    }

    @Test func staysInRangeAndComesBack() {
        #expect(TimerMinutes.step(1, up: false) == 1)
        #expect(TimerMinutes.step(180, up: true) == 180)
        // Subir y bajar regresa al mismo valor
        var value = 1
        while value < 180 {
            let next = TimerMinutes.step(value, up: true)
            #expect(next > value && TimerMinutes.step(next, up: false) == value)
            value = next
        }
    }
}
