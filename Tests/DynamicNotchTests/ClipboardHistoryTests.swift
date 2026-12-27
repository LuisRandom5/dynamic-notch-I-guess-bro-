import AppKit
import Testing
@testable import DynamicNotch

@Suite struct ClipboardHistoryTests {
    private func text(_ value: String, age: TimeInterval = 0) -> ClipboardEntry {
        ClipboardEntry(kind: ClipboardHistory.kind(of: value), content: .text(value), date: Date().addingTimeInterval(-age))
    }

    @Test func passwordsAreNeverKept() {
        #expect(ClipboardHistory.isPrivate(types: [.string, .init("org.nspasteboard.ConcealedType")], source: nil))
        #expect(ClipboardHistory.isPrivate(types: [.string], source: "com.apple.Passwords"))
        #expect(ClipboardHistory.isPrivate(types: [.string], source: "com.1password.1password"))
        #expect(!ClipboardHistory.isPrivate(types: [.string], source: "com.apple.Safari"))
    }

    @Test func links() {
        #expect(ClipboardHistory.kind(of: " https://www.youtube.com/watch?v=1\n") == .link)
        #expect(ClipboardHistory.kind(of: "mira https://youtube.com") == .text)
        #expect(ClipboardHistory.kind(of: "nota: algo") == .text)
        #expect(text("https://www.youtube.com/watch?v=1").title == "youtube.com")
    }

    @Test func copyingAgainOnlyMovesItUp() {
        let list = ["a", "b", "a"].reduce([ClipboardEntry]()) { ClipboardHistory.inserting(text($1), into: $0) }
        #expect(list.map(\.title) == ["a", "b"])
    }

    @Test func limitsKindsAndAge() {
        let list = [text("a"), text("https://x.com"), text("b", age: 100), text("c", age: 4_000)]
        func tidy(_ kinds: Set<ClipboardEntry.Kind>, _ limit: Int, _ life: TimeInterval?) -> [String] {
            ClipboardHistory.tidied(list, kinds: kinds, limit: limit, lifetime: life, now: Date()).map(\.title)
        }
        #expect(tidy([.text, .link], 2, nil) == ["a", "x.com"])
        #expect(tidy([.text], 10, 3_600) == ["a", "b"])
        #expect(tidy([], 10, nil).isEmpty)
    }

    @Test func imagesHaveATotalLimit() {
        let big = Data(count: 25_000_000)
        let list = (0..<2).map { _ in ClipboardEntry(kind: .image, content: .image(big)) }
        #expect(ClipboardHistory.tidied(list, kinds: [.image], limit: 10, lifetime: nil, now: Date()).count == 1)
    }

    @Test @available(macOS 15.4, *) func neverMakesMacOSAskOnEveryCopy() {
        #expect(ClipboardHistory.access(for: .alwaysAllow) == .allowed)
        #expect(ClipboardHistory.access(for: .ask) == .needsPermission)
        #expect(ClipboardHistory.access(for: .alwaysDeny) == .denied)
    }

    /// Con un portapapeles propio, no el tuyo
    @Test func readsTextImagesAndSkipsFiles() throws {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        board.clearContents()
        board.setString("hola", forType: .string)
        #expect(ClipboardHistory.read(board)?.content == .text("hola"))

        let bitmap = try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 300, pixelsHigh: 200, bitsPerSample: 8, samplesPerPixel: 4,
                                                   hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        board.clearContents()
        board.setData(try #require(bitmap.tiffRepresentation), forType: .tiff)
        let image = try #require(ClipboardHistory.read(board))
        #expect(image.kind == .image && image.thumbnail != nil)
        guard case .image(let data) = image.content else { Issue.record("no es imagen"); return }
        #expect(data.starts(with: [0x89, 0x50, 0x4E, 0x47]))

        board.clearContents()
        board.writeObjects([URL(fileURLWithPath: "/tmp/tarea.pdf") as NSURL])
        #expect(ClipboardHistory.read(board) == nil)
    }

    @Test func possiblePasswordsAreHiddenAndShortLived() {
        #expect(ClipboardHistory.tidied([text("Perro#2026")], kinds: [.text], limit: 5, lifetime: nil, now: Date()).first?.title == "••••••••")
        #expect(ClipboardHistory.tidied([text("Perro#2026", age: 400)], kinds: [.text], limit: 5, lifetime: nil, now: Date()).isEmpty)
        for normal in ["hola", "Tarea_final2.pdf", "luis2026@correo.com", "nos vemos a las 8!", "+52 81 1234 5678", "iPhone15Pro"] {
            #expect(!text(normal).isSecret, "\(normal)")
        }
    }

    @Test func looksLessOftenWhenNobodyIsThere() {
        let now = ClipboardHistory.interval(idle: 0, isSaving: false, isScreenOff: false)
        #expect(now < ClipboardHistory.interval(idle: 0, isSaving: true, isScreenOff: false))
        #expect(ClipboardHistory.interval(idle: 30, isSaving: false, isScreenOff: false) > 2)
        #expect(ClipboardHistory.interval(idle: 0, isSaving: false, isScreenOff: true) >= 10)
    }
}
