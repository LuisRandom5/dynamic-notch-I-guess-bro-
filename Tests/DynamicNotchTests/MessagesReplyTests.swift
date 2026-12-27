import Testing
@testable import DynamicNotch

@Suite struct MessagesReplyTests {
    @Test func cleansTheName() {
        #expect(MessagesObserverService.exactRecipient("\u{2068}Ana\u{2069} ") == "Ana")
        #expect(MessagesObserverService.exactRecipient("+52 81 1234 5678") == "+528112345678")
        #expect(MessagesObserverService.exactRecipient("Casa 2026") == "Casa 2026")
        #expect(MessagesObserverService.exactRecipient(" \u{200E}") == nil)
    }

    /// "Ana" no es "Mariana", ni un grupo donde esté Ana
    @Test func neverMatchesPartOfAName() {
        let script = MessagesObserverService.replyScript(message: "hola", recipient: "Ana")
        #expect(!script.contains("contains"))
        #expect(script.contains("(count of participants of c) is 1"))
        #expect(script.contains("return \"none\"") && !script.contains("iMessageService"))
        #expect(MessagesObserverService.replyScript(message: "hola", recipient: "+528112345678").contains("iMessageService"))
    }

    @Test func textCannotBreakOutOfTheScript() {
        let script = MessagesObserverService.replyScript(message: #"x" & (do shell script "ls") & "\"#, recipient: "Ana")
        #expect(script.contains(#"set reply to "x\" & (do shell script \"ls\") & \"\\""#))
    }
}
