import Testing
@testable import DynamicNotch

@Suite struct MusicOverlapTests {
    private func track(_ source: String, playing: Bool = true) -> MusicTrack {
        MusicTrack(title: "x", artist: "", album: "", artwork: nil, isPlaying: playing, playbackPosition: 0, duration: 100, appSource: source)
    }

    private func keeps(_ current: MusicTrack, elsewhere: Bool = false, _ incoming: MusicTrack) -> Bool {
        MusicService.musicKeepsItsPlace(current: current, isElsewhere: elsewhere, incoming: incoming)
    }

    /// Un reel de Instagram encima de Spotify se quedaba con la isla
    @Test func aReelDoesNotTakeTheIslandFromYourMusic() {
        #expect(keeps(track("Spotify"), track("YouTube")))
        #expect(keeps(track("Spotify"), track("Safari", playing: false)))
        #expect(keeps(track("Apple Music"), track("Google Chrome")))
    }

    @Test func videosShowWhenTheyAreWhatYouHear() {
        #expect(!keeps(track("Spotify", playing: false), track("YouTube")))
        #expect(!keeps(track("Spotify"), elsewhere: true, track("YouTube")))
        #expect(!keeps(track("YouTube"), track("Safari")))
        #expect(!keeps(track("Spotify"), track("Apple Music")))
    }
}
