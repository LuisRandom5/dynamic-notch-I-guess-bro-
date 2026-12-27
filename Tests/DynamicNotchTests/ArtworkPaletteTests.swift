import Testing
@testable import DynamicNotch

@Suite struct ArtworkPaletteTests {
    private func pixels(_ parts: [(Int, Double, Double, Double)]) -> [ArtworkPalette.Pixel] {
        parts.flatMap { part in (0..<part.0).map { _ in ArtworkPalette.Pixel(red: part.1, green: part.2, blue: part.3) } }
    }

    /// La portada blanca que daba barras verdes: blanco con una pizca de verde
    @Test func whiteCoversGiveWhiteBars() {
        #expect(ArtworkPalette.colors(pixels([(500, 0.95, 0.97, 0.95), (76, 0.1, 0.1, 0.1)])) == ArtworkPalette.neutral)
        #expect(ArtworkPalette.colors(pixels([(570, 0.02, 0.02, 0.02), (6, 0, 1, 0)])) == ArtworkPalette.neutral)
    }

    @Test func usesTheColorThatIsThere() {
        // Casi toda blanca con un logo rojo: rojo, no rosa ni verde
        let red = ArtworkPalette.colors(pixels([(480, 1, 1, 1), (96, 0.85, 0.1, 0.12)]))
        #expect(red.allSatisfy { $0.hue < 0.03 || $0.hue > 0.97 } && red[0].saturation > 0.8)
        // Amarilla: la segunda barra no se inventa un verde
        let yellow = ArtworkPalette.colors(pixels([(576, 0.95, 0.85, 0.1)]))
        #expect(yellow.allSatisfy { abs($0.hue - 0.147) < 0.02 })
    }

    @Test func twoColorsWhenThereAreTwo() {
        let both = ArtworkPalette.colors(pixels([(300, 0.1, 0.3, 0.9), (276, 0.95, 0.5, 0.1)])).map(\.hue).sorted()
        #expect(abs(both[0] - 0.08) < 0.03 && abs(both[1] - 0.625) < 0.03)
    }

    @Test func darkCoversStillShowOnBlack() {
        #expect(ArtworkPalette.colors(pixels([(576, 0.05, 0.1, 0.35)]))[0].brightness >= 0.82)
    }
}
