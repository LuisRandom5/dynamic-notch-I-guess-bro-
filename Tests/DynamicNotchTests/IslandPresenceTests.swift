import Testing
@testable import DynamicNotch

@Suite struct IslandPresenceTests {
    /// Un cambio de escritorio a medias no cuenta; lo barato va antes que una ventana nueva
    @Test func triesTheCheapFixFirst() {
        #expect((1...4).map(IslandPresence.remedy(misses:)) == [.nothing, .reassert, .rebuild, .rebuild])
    }
}
