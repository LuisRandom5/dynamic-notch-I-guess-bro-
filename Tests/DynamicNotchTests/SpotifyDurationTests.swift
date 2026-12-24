import Testing
@testable import DynamicNotch

@Suite struct SpotifyDurationTests {
    @Test func millisecondsBecomeSeconds() {
        #expect(MusicService.spotifySeconds(171_845) == 171.845)
        #expect(MusicService.spotifySeconds(5_000) == 5) // un anuncio corto
    }

    @Test func missingDurationUsesADefault() {
        #expect(MusicService.spotifySeconds(nil) == 180)
        #expect(MusicService.spotifySeconds(0) == 180)
    }
}
