import Foundation
import Testing
@testable import DynamicNotch

@Suite struct EnergySaverTests {
    @Test func automaticFollowsPowerSource() {
        #expect(EnergySaver.resolve(mode: .automatic, onBattery: true, lowPowerMode: false))
        #expect(EnergySaver.resolve(mode: .automatic, onBattery: false, lowPowerMode: true))
        #expect(!EnergySaver.resolve(mode: .automatic, onBattery: false, lowPowerMode: false))
    }

    @Test func manualModesIgnorePowerSource() {
        for battery in [true, false] {
            #expect(EnergySaver.resolve(mode: .always, onBattery: battery, lowPowerMode: false))
            #expect(!EnergySaver.resolve(mode: .never, onBattery: battery, lowPowerMode: true))
        }
    }

    /// Al activar el ahorro el temporizador se espacia, y al quitarlo vuelve a su ritmo
    @MainActor @Test func pacedTimerChangesPace() async throws {
        let saver = EnergySaver.shared
        defer { saver.debugOverride = nil }
        saver.debugOverride = false
        var ticks = 0
        let timer = PacedTimer(every: 0.05, saving: 30) { ticks += 1 }
        try await Task.sleep(nanoseconds: 500_000_000)
        #expect(ticks >= 3)
        saver.debugOverride = true
        let before = ticks
        try await Task.sleep(nanoseconds: 300_000_000)
        #expect(ticks == before)
        saver.debugOverride = false
        try await Task.sleep(nanoseconds: 500_000_000)
        #expect(ticks > before)
        timer.invalidate()
        let end = ticks
        try await Task.sleep(nanoseconds: 200_000_000)
        #expect(ticks == end)
    }
}
