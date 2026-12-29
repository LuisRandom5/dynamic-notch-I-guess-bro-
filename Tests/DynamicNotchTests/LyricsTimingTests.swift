import Testing
import Foundation
import Metal
@testable import DynamicNotch

struct LyricsTimingTests {
    private let song = """
    [00:10.00] Mira cómo cae la tarde
    [00:14.00] sobre la azotea azul
    [00:18.00]
    [00:32.00] Vuelve cuando quieras
    [00:36.00] que aquí te guardo la luz
    """

    @Test func silencesBecomeDots() {
        let items = LyricsTiming.items(LyricsService.parseLRC(song))
        #expect(items.map(\.isDots) == [true, false, false, true, false, false])
        #expect(items[2].end == 18) // lo dice la marca vacía
        #expect(items[3].end == 32)
    }

    @Test func followsThePosition() {
        let items = LyricsTiming.items(LyricsService.parseLRC(song))
        #expect(LyricsTiming.current(items, at: 11) == 1)
        #expect(LyricsTiming.current(items, at: 25) == 3)
        #expect(LyricsTiming.current(items, at: 300) == 5)
        #expect(LyricsTiming.current([], at: 5) == nil)
    }

    /// Se llena de izquierda a derecha y termina antes de que entre la siguiente
    @Test func fillsBeforeTheNextLine() {
        let lines = LyricsService.parseLRC(song), items = LyricsTiming.items(lines)
        let first = LyricsTiming.progress(lines[0], in: items[1], at: 11), later = LyricsTiming.progress(lines[0], in: items[1], at: 13)
        #expect(LyricsTiming.progress(lines[0], in: items[1], at: 9) == 0)
        #expect(first > 0 && first < later && later < 1)
        #expect(LyricsTiming.progress(lines[0], in: items[1], at: 14) == 1)
    }

    /// Una pausa larga no hace que una línea corta se llene en cámara lenta
    @Test func aLongPauseDoesNotSlowTheLine() {
        var line = LyricLine(timestamp: 10, text: "Hola otra vez")
        #expect(LyricsTiming.sungTime(line, next: 40, pace: 0.1) < 2)
        line.end = 15
        #expect(LyricsTiming.sungTime(line, next: 40, pace: 0.1) == 5)
    }

    @Test func usesTheTimeOfEachWordWhenItComes() {
        let line = LyricsService.parseLRC("[00:10.00] <00:10.00> Hola <00:12.00> mundo")[0]
        #expect(line.text == "Hola mundo")
        let item = LyricsTiming.Item(line: 0, start: 10, end: 13)
        #expect(abs(LyricsTiming.progress(line, in: item, at: 12) - 5.0 / 11) < 0.01)
        #expect(LyricsService.words(in: "te quiero <3").isEmpty)
    }
}

struct LivingCoverTests {
    /// El dibujo va como texto: si tiene un error, sólo se nota al abrirlo
    @Test func theDrawingCompiles() throws {
        guard let device = MTLCreateSystemDefaultDevice() else { return }
        let library = try device.makeLibrary(source: LivingCoverRenderer.shader, options: nil)
        #expect(library.functionNames.sorted() == ["coverFragment", "coverVertex"])
    }

    @Test func lettersLightUpFromLeftToRight() {
        #expect(LyricGlyph.sung(0, of: 20, progress: 0) == 0)
        #expect(LyricGlyph.sung(19, of: 20, progress: 1) == 1)
        #expect(LyricGlyph.sung(2, of: 20, progress: 0.5) > LyricGlyph.sung(15, of: 20, progress: 0.5))
    }
}
