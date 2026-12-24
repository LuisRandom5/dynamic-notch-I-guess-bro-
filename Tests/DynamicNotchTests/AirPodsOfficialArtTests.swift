import Testing
@testable import DynamicNotch

/// Nada de Apple se descarga sin que la persona lo acepte
@Suite struct AirPodsOfficialArtTests {
    @Test func newPeopleAreAsked() {
        #expect(AirPodsOfficialArt.initialChoice(saved: nil, hasDownloads: false) == .unasked)
        #expect(AirPodsOfficialArt.initialChoice(saved: "algo raro", hasDownloads: false) == .unasked)
    }

    @Test func existingDownloadsKeepWorkingAndTheAnswerWins() {
        #expect(AirPodsOfficialArt.initialChoice(saved: nil, hasDownloads: true) == .allowed)
        #expect(AirPodsOfficialArt.initialChoice(saved: "declined", hasDownloads: true) == .declined)
        #expect(AirPodsOfficialArt.initialChoice(saved: "allowed", hasDownloads: false) == .allowed)
    }
}
