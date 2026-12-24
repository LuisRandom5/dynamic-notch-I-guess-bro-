import Testing
@testable import DynamicNotch

@Suite struct WhatsAppViewingTests {
    @Test func onlyTheRealPageCounts() {
        #expect(WhatsAppWebObserverService.isWhatsAppWeb("https://web.whatsapp.com/"))
        #expect(!WhatsAppWebObserverService.isWhatsAppWeb("https://www.google.com/search?q=web.whatsapp.com"))
        #expect(!WhatsAppWebObserverService.isWhatsAppWeb("https://web.whatsapp.com.example.com/"))
        #expect(!WhatsAppWebObserverService.isWhatsAppWeb(""))
        #expect(!WhatsAppWebObserverService.isWhatsAppWeb(nil))
    }

    @Test func asksTheRightTabPerBrowser() {
        #expect(WhatsAppWebObserverService.frontTabScript(for: "com.apple.Safari")?.contains("current tab") == true)
        #expect(WhatsAppWebObserverService.frontTabScript(for: "com.google.Chrome")?.contains("active tab") == true)
        #expect(WhatsAppWebObserverService.frontTabScript(for: "com.apple.finder") == nil)
    }
}
