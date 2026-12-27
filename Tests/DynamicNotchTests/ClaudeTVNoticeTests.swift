import Foundation
import Testing
@testable import DynamicNotch

@Suite struct ClaudeTVNoticeTests {
    @Test func saysProjectAndTime() {
        #expect(TVNotifier.claudeNotice(project: "Dynamic Notch", duration: 12 * 60 + 10).message == "Dynamic Notch · 12 min")
        #expect(TVNotifier.claudeNotice(project: "", duration: 65).message == "1 min")
        #expect(TVNotifier.claudeNotice(project: "x", duration: 3 * 3600 + 300).message == "x · 3 h 5 min")
    }

    @Test func errorsSayWhy() {
        let usage = TVNotifier.claudeWaitingNotice(project: "x", needs: "error", reason: "usage")
        #expect(usage.title == "Claude tuvo un problema" && usage.message == "x · Se acabó el uso por ahora")
        #expect(TVNotifier.claudeWaitingNotice(project: "", needs: "error").message == "Revísalo en la Mac")
    }

    @MainActor @Test func casaTVDrawsItsOwnMark() throws {
        let data = try #require(TVNotifier.casaTVPayload(TVNotifier.claudeNotice(project: "x", duration: 60), corner: .topRight))
        let json = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(json["icon"] as? String == "CLAUDE")
    }
}

@Suite struct TimerTVNoticeTests {
    @Test func saysHowLongItWas() {
        #expect(TVNotifier.timerLength(45) == "45 s")
        #expect(TVNotifier.timerLength(15 * 60) == "15 min")
        #expect(TVNotifier.timerLength(90) == "1 min 30 s")
        #expect(TVNotifier.timerLength(2 * 3600 + 300) == "2 h 5 min")
    }

    @MainActor @Test func everyMacNoticeHasIconAndKey() throws {
        let notices = [TVNotifier.timerNotice(duration: 60), TVNotifier.passwordNotice(),
                       TVNotifier.claudeWaitingNotice(project: "x", needs: "question")]
        var keys: Set<String> = []
        for notice in notices {
            let data = try #require(TVNotifier.casaTVPayload(notice, corner: .topRight))
            let json = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
            #expect(json["icon"] as? String != "HOUSE")
            keys.insert(try #require(json["key"] as? String))
        }
        #expect(keys.count == notices.count)
    }
}

@Suite struct CasaTVConfirmationTests {
    private func missed(_ json: String) -> Bool { TVNotifier.tvAppMissed("washer", within: 300, status: Data(json.utf8)) }

    @Test func onlyWhenTheTVReallyDidNotShowIt() {
        #expect(missed(#"{"screenOn":true,"shown":{}}"#))
        #expect(missed(#"{"screenOn":true,"shown":{"washer":9000}}"#))
        #expect(!missed(#"{"screenOn":true,"shown":{"washer":40}}"#))
        #expect(!missed(#"{"screenOn":false,"shown":{}}"#))
        #expect(!missed(#"{"app":"casa-tv","version":"1.7"}"#))
    }
}
