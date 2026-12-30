import Testing
@testable import DynamicNotch

@Suite struct LiquidGlassOptionTests {
    /// Al volver a encender Liquid Glass regresa el cristal que tenía la persona, nunca el negro
    @Test func remembersWhichGlassYouHad() {
        #expect(AppState.glassMode(remembered: "clearGlass") == .clearGlass)
        #expect(AppState.glassMode(remembered: "darkGlass") == .darkGlass)
        #expect(AppState.glassMode(remembered: "oled") == .darkGlass)
        #expect(AppState.glassMode(remembered: nil) == .darkGlass)
    }
}
