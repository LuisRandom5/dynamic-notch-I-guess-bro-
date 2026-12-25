import Foundation
import Testing
@testable import DynamicNotch

@Suite struct ScreenshotShelfTests {
    /// Spotlight también avisa de capturas viejas cuando las indexa
    @Test func onlyNewCaptures() {
        let now = Date()
        #expect(ScreenshotShelf.isRecent(created: now.addingTimeInterval(-3), now: now))
        #expect(!ScreenshotShelf.isRecent(created: now.addingTimeInterval(-3_600), now: now))
    }
}
