import SwiftUI
import CoreText

/// Letras de vidrio (Liquid Glass), como la hora de la pantalla bloqueada de macOS: el material de Apple recortado con la
/// forma de las letras. macOS no lo hace con texto, sólo con figuras, así que aquí el texto se convierte en su contorno.
struct GlassText: View {
    let layout: GlyphLayout
    /// 0 = transparente, 1 = casi blanco
    let whiteness: Double

    /// El material existe desde macOS 26; con Reducir transparencia, letras normales
    static var isAvailable: Bool {
        if #available(macOS 26.0, *) { return !NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency }
        return false
    }

    var body: some View {
        if #available(macOS 26.0, *) {
            Color.clear
                .frame(width: layout.size.width, height: layout.size.height)
                .glassEffect(.clear.tint(.white.opacity(0.12 + 0.6 * whiteness)), in: GlyphShape(layout: layout))
        } else {
            GlyphShape(layout: layout).fill(.white).frame(width: layout.size.width, height: layout.size.height)
        }
    }
}

struct GlyphShape: Shape {
    let layout: GlyphLayout
    func path(in rect: CGRect) -> Path { layout.outline.applying(CGAffineTransform(translationX: rect.minX, y: rect.minY)) }
}

/// Un texto acomodado en renglones y convertido en contornos, letra por letra
final class GlyphLayout: @unchecked Sendable {
    let size: CGSize
    let outline: Path
    /// En orden de lectura, sin los espacios
    let glyphs: [Path]

    private static let cache: NSCache<NSString, GlyphLayout> = {
        let cache = NSCache<NSString, GlyphLayout>()
        cache.countLimit = 300 // una canción larga y la hora
        return cache
    }()

    static func of(_ text: String, font: CTFont, width: CGFloat = .greatestFiniteMagnitude) -> GlyphLayout {
        let key = "\(CTFontCopyPostScriptName(font))|\(CTFontGetSize(font))|\(Int(min(width, 100_000)))|\(text)" as NSString
        if let known = cache.object(forKey: key) { return known }
        let layout = GlyphLayout(text, font: font, width: width)
        cache.setObject(layout, forKey: key)
        return layout
    }

    private init(_ text: String, font: CTFont, width: CGFloat) {
        let string = NSAttributedString(string: text, attributes: [NSAttributedString.Key(kCTFontAttributeName as String): font])
        let typesetter = CTTypesetterCreateWithAttributedString(string)
        let ascent = CTFontGetAscent(font), lineHeight = ceil(ascent + CTFontGetDescent(font) + CTFontGetLeading(font))
        var glyphs: [Path] = [], widest: CGFloat = 0, top: CGFloat = 0, start = 0
        while start < string.length {
            let count = max(1, CTTypesetterSuggestLineBreak(typesetter, start, Double(min(width, 100_000))))
            let line = CTTypesetterCreateLine(typesetter, CFRange(location: start, length: count))
            widest = max(widest, CTLineGetTypographicBounds(line, nil, nil, nil) - CTLineGetTrailingWhitespaceWidth(line))
            glyphs += Self.outlines(of: line, baseline: top + ascent)
            top += lineHeight
            start += count
        }
        self.glyphs = glyphs
        size = CGSize(width: ceil(widest), height: top)
        outline = glyphs.reduce(into: Path()) { $0.addPath($1) }
    }

    private static func outlines(of line: CTLine, baseline: CGFloat) -> [Path] {
        (CTLineGetGlyphRuns(line) as? [CTRun] ?? []).flatMap { run -> [Path] in
            let count = CTRunGetGlyphCount(run)
            var ids = [CGGlyph](repeating: 0, count: count), positions = [CGPoint](repeating: .zero, count: count)
            CTRunGetGlyphs(run, CFRange(), &ids)
            CTRunGetPositions(run, CFRange(), &positions)
            // La de cada tramo: un acento raro o un emoji puede venir de otra letra
            guard let font = (CTRunGetAttributes(run) as NSDictionary)[kCTFontAttributeName] else { return [] }
            return (0..<count).compactMap { index in
                // Core Text cuenta hacia arriba y SwiftUI hacia abajo
                var place = CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: positions[index].x, ty: baseline - positions[index].y)
                return CTFontCreatePathForGlyph(font as! CTFont, ids[index], &place).map { Path($0) }
            }
        }
    }
}

/// Una línea de la canción en vidrio: la que suena es transparente y se va llenando de blanco; las demás, atenuadas
struct GlassLyricLine: View {
    let layout: GlyphLayout
    let progress: Double
    let isCurrent: Bool
    let whiteness: Double

    var body: some View {
        ZStack(alignment: .topLeading) {
            GlyphShape(layout: layout).fill(.white.opacity(isCurrent ? 0 : LyricGlyph.dim))
            if isCurrent {
                GlassText(layout: layout, whiteness: whiteness).transition(.opacity)
                Canvas(opaque: false, rendersAsynchronously: false) { context, _ in
                    for (index, glyph) in layout.glyphs.enumerated() {
                        let sung = LyricGlyph.sung(index, of: layout.glyphs.count, progress: progress)
                        if sung > 0 { context.fill(glyph, with: .color(.white.opacity(sung * 0.96))) }
                    }
                }
                .transition(.opacity)
            }
        }
        .frame(width: layout.size.width, height: layout.size.height, alignment: .topLeading)
    }
}
