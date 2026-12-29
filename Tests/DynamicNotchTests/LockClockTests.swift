import Testing
import AppKit
@testable import DynamicNotch

struct LockClockTests {
    private let evening = DateComponents(calendar: .current, year: 2026, month: 12, day: 28, hour: 19, minute: 5).date!

    /// Como la Mac: 12 horas en México, 24 en España, y sin "p. m."
    @Test func followsTheMac() {
        #expect(LockClock.formatter(locale: Locale(identifier: "es_ES@rg=mxzzzz")).string(from: evening) == "7:05")
        #expect(LockClock.formatter(locale: Locale(identifier: "en_US")).string(from: evening) == "7:05")
        #expect(LockClock.formatter(locale: Locale(identifier: "es_ES")).string(from: evening) == "19:05")
    }
}

struct GlassTextTests {
    private let font = NSFont.systemFont(ofSize: 34, weight: .bold)

    /// Cada letra con su contorno y dentro de lo que mide el texto
    @Test func textBecomesOutlines() {
        let line = GlyphLayout.of("Hola azotea", font: font)
        #expect(line.glyphs.count == 10) // el espacio no se dibuja
        #expect(CGRect(origin: .zero, size: line.size).insetBy(dx: -4, dy: -4).contains(line.outline.boundingRect))
        #expect(line.glyphs[0].boundingRect.minX < line.glyphs[9].boundingRect.minX)
    }

    @Test func longLinesWrap() {
        let one = GlyphLayout.of("Domingo en la azotea, tu risa y mi café", font: font)
        let wrapped = GlyphLayout.of("Domingo en la azotea, tu risa y mi café", font: font, width: 380)
        #expect(wrapped.size.width <= 380 && abs(wrapped.size.height - one.size.height * 2) < 1)
        #expect(wrapped.glyphs.count == one.glyphs.count)
        #expect(GlyphLayout.of("", font: font).glyphs.isEmpty)
    }

    @Test func everyWeightHasItsNumbers() {
        #expect(Set(LockClock.Weight.allCases.map { CTFontCopyPostScriptName(LockClock.numerals(size: 50, weight: $0)) as String }).count == 3)
    }
}

struct ClockLegibilityTests {
    /// Sólo sobre algo claro hace falta la sombra
    @Test func onlyBrightCoversNeedHelp() {
        #expect(LockClock.glare(0.2) == 0)
        #expect(LockClock.glare(0.95) == 1)
        #expect(LockClock.glare(0.6) > 0 && LockClock.glare(0.6) < 1)
    }

    /// Mide arriba, donde va la hora, y no abajo
    @Test func looksAtTheTop() {
        func cover(top: NSColor, bottom: NSColor) -> NSImage {
            NSImage(size: NSSize(width: 200, height: 200), flipped: true) { _ in
                top.setFill(); NSRect(x: 0, y: 0, width: 200, height: 100).fill()
                bottom.setFill(); NSRect(x: 0, y: 100, width: 200, height: 100).fill()
                return true
            }
        }
        #expect(LivingCoverView.brightnessBehindClock(cover(top: .white, bottom: .black)) > 0.9)
        #expect(LivingCoverView.brightnessBehindClock(cover(top: .black, bottom: .white)) < 0.1)
    }
}
