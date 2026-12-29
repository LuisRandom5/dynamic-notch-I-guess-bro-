import Testing
import Foundation
@testable import DynamicNotch

struct LowBatteryTests {
    /// Si la Mac despierta en 4 %, es un aviso y no tres
    @Test func onlyOneNoticeAtATime() {
        #expect(BatteryService.crossedThresholds(percentage: 4, alerted: []) == [20, 10, 5])
        #expect(BatteryService.crossedThresholds(percentage: 15, alerted: []) == [20])
        #expect(BatteryService.crossedThresholds(percentage: 9, alerted: [20]) == [10])
        #expect(BatteryService.crossedThresholds(percentage: 9, alerted: [20, 10]).isEmpty)
        #expect(BatteryService.crossedThresholds(percentage: 60, alerted: []).isEmpty)
    }

    /// El anillo sale de la batería, crece y se apaga antes del siguiente
    @Test func theRadarGrowsAndFades() {
        let start = LowBatteryPulse.at(0.2), middle = LowBatteryPulse.at(0.7), end = LowBatteryPulse.at(1.8)
        #expect(start.ring == 1 && start.width < middle.width && middle.width < end.width)
        #expect(end.ring == 0 && end.glow == 0)
        #expect(abs(end.width - end.height) < 2) // ya es un círculo
        #expect(abs(LowBatteryPulse.at(0.3).width - LowBatteryPulse.at(0.3 + LowBatteryPulse.period).width) < 0.001)
        #expect(LowBatteryPulse.at(-1).ring == 0)
    }

    @Test func findsTheShortcut() {
        #expect(LowPowerMode.shortcut(in: "Fotos\nModo de bajo consumo\nOtro") == "Modo de bajo consumo")
        #expect(LowPowerMode.shortcut(in: "Fotos\nNo usar bajo consumo") == nil)
    }
}
