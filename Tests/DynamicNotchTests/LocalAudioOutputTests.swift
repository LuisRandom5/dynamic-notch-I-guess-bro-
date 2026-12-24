import Testing
@testable import DynamicNotch

@Suite struct LocalAudioOutputTests {
    private func elsewhere(player: Bool?, anything: Bool, silent: Double) -> Bool {
        LocalAudioOutput.isPlayingElsewhere(.init(playerIsPlayingHere: player, anythingIsPlayingHere: anything), silentFor: silent)
    }

    @Test func spotifyOnTheConsole() {
        #expect(elsewhere(player: false, anything: false, silent: 0))
        // Un video en Safari no convierte a Spotify en local
        #expect(elsewhere(player: false, anything: true, silent: 0))
    }

    /// Una canción protegida suena aquí aunque la captura sólo oiga silencio
    @Test func protectedSongIsStillLocal() {
        #expect(!elsewhere(player: true, anything: true, silent: 60))
        #expect(!elsewhere(player: nil, anything: true, silent: 60))
    }

    @Test func unknownPlayerNeedsSustainedSilence() {
        #expect(!elsewhere(player: nil, anything: false, silent: 1))
        #expect(elsewhere(player: nil, anything: false, silent: 5))
    }
}
