import Testing
@testable import DynamicNotch

@Suite struct LiveAudioDemandTests {
    private func needed(_ places: Set<LiveAudioDemand.Place>, asleep: Bool = false, locked: Bool = false, hidden: Bool = false) -> Bool {
        LiveAudioDemand.isNeeded(places: places, isAsleep: asleep, isLocked: locked, isIslandHidden: hidden)
    }

    /// Sin barras a la vista (p. ej. en Safari, con la pura portada) no se escucha nada
    @Test func onlyListensWhenBarsAreVisible() {
        #expect(needed([.island]))
        #expect(!needed([]))
        #expect(!needed([.island], asleep: true))
        #expect(!needed([.island], hidden: true))
        #expect(!needed([.island], locked: true))
        #expect(needed([.lockScreen], locked: true))
    }

    /// El golpe llega arriba y lo suave casi no se levanta; los graves, más que el resto
    @Test func bassHitsStandOut() {
        #expect(AudioVisualizer.expressive(0.85, bar: 0) == 1)
        #expect(AudioVisualizer.expressive(0.25, bar: 0) < 0.2)
        let bass = AudioVisualizer.expressive(0.8, bar: 0) - AudioVisualizer.expressive(0.3, bar: 0)
        let voice = AudioVisualizer.expressive(0.8, bar: 3) - AudioVisualizer.expressive(0.3, bar: 3)
        #expect(bass > voice && voice > 0.5)
        #expect(AudioVisualizer.ceiling(bar: 0) > AudioVisualizer.ceiling(bar: 3))
    }
}
