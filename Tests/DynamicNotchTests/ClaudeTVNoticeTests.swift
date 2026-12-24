import Foundation
import Testing
@testable import DynamicNotch

@Suite struct ClaudeTVNoticeTests {
    @Test func saysProjectAndTime() {
        #expect(TVNotifier.claudeNotice(project: "Dynamic Notch", duration: 12 * 60 + 10).message == "Dynamic Notch · 12 min")
        #expect(TVNotifier.claudeNotice(project: "", duration: 65).message == "1 min")
        #expect(TVNotifier.claudeNotice(project: "x", duration: 3 * 3600 + 300).message == "x · 3 h 5 min")
    }

    @MainActor @Test func casaTVDrawsItsOwnMark() throws {
        let data = try #require(TVNotifier.casaTVPayload(TVNotifier.claudeNotice(project: "x", duration: 60), corner: .topRight))
        let json = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(json["icon"] as? String == "CLAUDE")
    }
}
