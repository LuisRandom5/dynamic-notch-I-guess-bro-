import Testing
@testable import DynamicNotch

@Suite struct IslandPresenceTests {
    /// Un cambio de escritorio a medias no cuenta; lo barato va antes que una ventana nueva
    @Test func triesTheCheapFixFirst() {
        #expect((1...4).map(IslandPresence.remedy(misses:)) == [.nothing, .reassert, .rebuild, .rebuild])
    }

    /// Tras dormir la Mac quedaba en un solo escritorio y no se notaba hasta cambiar
    @Test func noticesItBeforeYouSwitch() {
        #expect(!IslandPresence.isMissingSpaces(window: [2397, 435], displays: [[2397, 435]]))
        #expect(IslandPresence.isMissingSpaces(window: [435], displays: [[2397, 435]]))
        #expect(IslandPresence.isMissingSpaces(window: [], displays: [[2397, 435]]))
        // Un solo escritorio, y otra pantalla con los suyos
        #expect(!IslandPresence.isMissingSpaces(window: [1], displays: [[1]]))
        #expect(!IslandPresence.isMissingSpaces(window: [1, 2], displays: [[1, 2], [7, 8]]))
    }
}
