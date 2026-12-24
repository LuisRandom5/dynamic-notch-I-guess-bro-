import Testing
@testable import DynamicNotch

@Suite struct PlaybackLocationTests {
    let console = SpotifyDevice(id: "ps5", name: "PS5-416", type: "GAMECONSOLE", isBusy: true)
    let stick = SpotifyDevice(id: "stick", name: "Fire TV", type: "TV", isBusy: true)

    @Test func onlyBusyDeviceIsTheOne() {
        #expect(PlaybackLocation.pick(busy: [console], busyAtHome: [], chosenId: nil) == console)
        #expect(PlaybackLocation.pick(busy: [], busyAtHome: [], chosenId: nil) == nil)
    }

    @Test func severalBusyDevicesAreNotGuessed() {
        #expect(PlaybackLocation.pick(busy: [console, stick], busyAtHome: [], chosenId: nil) == nil)
    }

    /// El Fire TV seguía ocupado con la música en la Mac: lo usa otra persona
    @Test func deviceBusyWhilePlayingHereIsDiscarded() {
        #expect(PlaybackLocation.pick(busy: [console, stick], busyAtHome: ["stick"], chosenId: nil) == console)
        #expect(PlaybackLocation.pick(busy: [stick], busyAtHome: ["stick"], chosenId: nil) == nil)
    }

    @Test func chosenDeviceWinsWhileBusy() {
        #expect(PlaybackLocation.pick(busy: [console, stick], busyAtHome: ["ps5"], chosenId: "ps5") == console)
        #expect(PlaybackLocation.pick(busy: [stick], busyAtHome: [], chosenId: "ps5") == stick)
    }

    @Test func readsAndCleansDeviceInfo() throws {
        let device = try #require(SpotifyDevice(info: ["deviceID": "x", "remoteName": "", "modelDisplayName": "Echo_Dot",
                                                       "deviceType": "SPEAKER", "availability": ""]))
        #expect(device.name == "Echo Dot")
        #expect(!device.isBusy)
        let long = try #require(SpotifyDevice(info: ["deviceID": "x", "remoteName": "a\nb" + String(repeating: "c", count: 90),
                                                     "availability": "BUSY"]))
        #expect(long.name.count == 40 && long.name.hasPrefix("abc"))
        #expect(long.isBusy)
        #expect(SpotifyDevice(info: ["remoteName": "sin id"]) == nil)
    }
}
