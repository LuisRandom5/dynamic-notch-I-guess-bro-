import SwiftUI
import AppKit

/// Letra que sigue la canción, con el movimiento de la de Apple Music: la línea que suena crece y se va llenando letra por
/// letra, las demás esperan desenfocadas, y al avanzar suben una tras otra (no todas de golpe). Con la rueda o dos dedos se
/// recorre completa; al soltar un momento, regresa sola a donde va.
struct SyncedLyricsView: View {
    @ObservedObject var lyrics: LyricsService
    var isPlaying: Bool

    @ObservedObject private var appState = AppState.shared
    @StateObject private var browsing = LyricsBrowsing()
    @StateObject private var ruler = LyricsRuler()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let fontSize: CGFloat = 34
    static var font: NSFont { .systemFont(ofSize: fontSize, weight: .bold) }
    static let spacing: CGFloat = 26
    /// Dónde se detiene la línea que suena
    private static let anchor: CGFloat = 0.34

    var body: some View {
        GeometryReader { geo in
            let items = lyrics.items, current = lyrics.currentItem
            let glass = appState.usesGlassLyrics && GlassText.isAvailable ? appState.glassTextWhiteness : nil
            let tops = ruler.tops(items: items, lines: lyrics.lines, width: geo.size.width, current: current, isGlass: glass != nil)
            let base = geo.size.height * Self.anchor - (tops.indices.contains(current) ? tops[current] : 0) + browsing.offset
            ZStack(alignment: .topLeading) {
                ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                    let y = base + tops[index]
                    // Sólo lo que se ve (y un poco más, para que entre ya en movimiento)
                    if y > -260, y < geo.size.height + 320 {
                        row(item, index: index, current: current, width: geo.size.width, glass: glass)
                            .frame(width: geo.size.width, alignment: .topLeading)
                            .offset(y: y)
                            .animation(browsing.isBrowsing ? nil : advance(index - current), value: current)
                            .animation(browsing.isBrowsing ? nil : .spring(response: 0.6, dampingFraction: 0.9), value: browsing.offset)
                            .transition(.identity)
                    }
                }
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
            .contentShape(Rectangle())
            .onHover { browsing.isHovered = $0 }
            .onAppear { browsing.start() }
            .onDisappear { browsing.stop() }
            .onChange(of: lyrics.lines) { _, _ in browsing.reset() }
        }
        .mask(LyricsFadeMask())
    }

    /// La que suena sale primero y cada una de abajo la sigue un instante después
    private func advance(_ distance: Int) -> Animation {
        guard !reduceMotion else { return .easeInOut(duration: 0.3) }
        return .spring(response: 0.62, dampingFraction: 0.82).delay(Double(min(max(distance, 0), 7)) * 0.045)
    }

    @ViewBuilder
    private func row(_ item: LyricsTiming.Item, index: Int, current: Int, width: CGFloat, glass: Double?) -> some View {
        let isCurrent = index == current
        if let place = item.line, lyrics.lines.indices.contains(place) {
            let line = lyrics.lines[place]
            LyricLineView(line: line, item: item, lyrics: lyrics, isCurrent: isCurrent, isPlaying: isPlaying, width: width, glass: glass) {
                browsing.reset()
                lyrics.seekToLine(line)
            }
            .blur(radius: isCurrent || browsing.isBrowsing || reduceMotion ? 0 : min(4.5, 0.8 + CGFloat(abs(index - current)) * 0.75))
            .animation(.easeOut(duration: 0.4), value: isCurrent)
            .animation(.easeOut(duration: 0.25), value: browsing.isBrowsing)
        } else {
            InstrumentalDots(item: item, lyrics: lyrics, isPlaying: isPlaying, isCurrent: isCurrent)
        }
    }
}

// MARK: - Una línea

private struct LyricLineView: View {
    let line: LyricLine
    let item: LyricsTiming.Item
    let lyrics: LyricsService
    let isCurrent: Bool
    let isPlaying: Bool
    let width: CGFloat
    /// Qué tan blanco es el vidrio; nil = letras normales
    let glass: Double?
    let onTap: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: onTap) {
            // El reloj sólo corre en la línea que suena
            TimelineView(.animation(minimumInterval: 1 / 30, paused: !isCurrent || !isPlaying)) { _ in
                text(progress: LyricsTiming.progress(line, in: item, at: lyrics.lyricPosition))
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .background {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(.white.opacity(isHovered ? 0.09 : 0))
                    .padding(.horizontal, -14)
                    .padding(.vertical, -9)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .scaleEffect(isCurrent ? 1 : 0.955, anchor: .leading)
        .onHover { isHovered = $0 }
        .animation(.easeOut(duration: 0.15), value: isHovered)
        .accessibilityLabel(line.text)
    }

    @ViewBuilder
    private func text(progress: Double) -> some View {
        // Un emoji no tiene contorno: esa línea va normal
        if let glass, !line.text.unicodeScalars.contains(where: \.properties.isEmojiPresentation) {
            GlassLyricLine(layout: .of(line.text, font: SyncedLyricsView.font, width: width), progress: progress, isCurrent: isCurrent, whiteness: glass)
        } else {
            plainText(progress: progress)
        }
    }

    @ViewBuilder
    private func plainText(progress: Double) -> some View {
        let label = Text(line.text)
            .font(.system(size: SyncedLyricsView.fontSize, weight: .bold))
            .foregroundStyle(.white)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
        if #available(macOS 15.0, *) {
            label.textRenderer(LyricRenderer(progress: progress, light: isCurrent ? 1 : 0))
        } else {
            label.opacity(isCurrent ? 1 : LyricGlyph.dim)
        }
    }
}

/// Cuánto brilla y cuánto sube cada letra según por dónde va la voz
enum LyricGlyph {
    /// Lo que se ve de lo que aún no se canta
    static let dim = 0.34
    /// Letras que se están encendiendo a la vez: el borde es suave, no un corte
    static let edge = 3.2

    /// 0 = todavía no, 1 = ya se cantó
    static func sung(_ index: Int, of count: Int, progress: Double) -> Double {
        // El borde entra y sale completo: en 0 no hay nada encendido y en 1, todo
        let front = progress * (Double(count) + edge)
        let amount = min(1, max(0, (front - Double(index)) / edge))
        return amount * amount * (3 - 2 * amount)
    }
}

@available(macOS 15.0, *)
private struct LyricRenderer: TextRenderer {
    var progress: Double
    /// 1 = es la línea que suena. Lo demás se dibuja parejo y atenuado
    var light: Double

    var animatableData: Double {
        get { light }
        set { light = newValue }
    }

    /// La letra que sube no se corta
    var displayPadding: EdgeInsets { EdgeInsets(top: 4, leading: 2, bottom: 2, trailing: 2) }

    func draw(layout: Text.Layout, in context: inout GraphicsContext) {
        let count = layout.reduce(0) { $0 + $1.reduce(0) { $0 + $1.count } }
        var index = 0
        for line in layout {
            for run in line {
                for glyph in run {
                    let sung = LyricGlyph.sung(index, of: count, progress: progress)
                    var copy = context
                    copy.opacity = LyricGlyph.dim + (1 - LyricGlyph.dim) * sung * light
                    copy.translateBy(x: 0, y: -2.2 * sung * light)
                    copy.draw(glyph)
                    index += 1
                }
            }
        }
    }
}

// MARK: - Parte sin voz

/// Tres puntos que se van llenando, respiran, y al final se juntan para dar paso a la voz
private struct InstrumentalDots: View {
    let item: LyricsTiming.Item
    let lyrics: LyricsService
    let isPlaying: Bool
    let isCurrent: Bool

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: !isCurrent || !isPlaying)) { _ in
            let position = lyrics.lyricPosition
            let progress = min(1, max(0, (position - item.start) / max(0.1, item.end - item.start)))
            let leaving = min(1, max(0, 1 - (item.end - position) / 0.5))
            HStack(spacing: 9) {
                ForEach(0..<3, id: \.self) { dot in
                    Circle()
                        .fill(.white.opacity(0.28 + 0.72 * min(1, max(0, progress * 3 - Double(dot)))))
                        .frame(width: 13, height: 13)
                }
            }
            .scaleEffect((1 + 0.07 * sin(position * 2.2)) * (1 - 0.75 * leaving), anchor: .leading)
            .opacity(1 - leaving)
        }
        .frame(height: LyricsRuler.dotsHeight, alignment: .leading)
        .opacity(isCurrent ? 1 : 0)
        .scaleEffect(isCurrent ? 1 : 0.4, anchor: .leading)
        .accessibilityHidden(true)
    }
}

// MARK: - Medidas

/// Alto de cada línea. Se mide el texto aparte para saber dónde va cada una sin tener que dibujarlas todas.
private final class LyricsRuler: ObservableObject {
    static let dotsHeight: CGFloat = 34
    private var heights: [CGFloat] = []
    private var measured: (items: [LyricsTiming.Item], width: CGFloat, isGlass: Bool) = ([], 0, false)

    func tops(items: [LyricsTiming.Item], lines: [LyricLine], width: CGFloat, current: Int, isGlass: Bool) -> [CGFloat] {
        if measured.items != items || measured.width != width || measured.isGlass != isGlass {
            measured = (items, width, isGlass)
            let font = SyncedLyricsView.font
            heights = items.map { item in
                guard let place = item.line, lines.indices.contains(place) else { return Self.dotsHeight }
                if isGlass { return GlyphLayout.of(lines[place].text, font: font, width: width).size.height }
                let size = NSAttributedString(string: lines[place].text, attributes: [.font: font])
                    .boundingRect(with: CGSize(width: max(40, width - 2), height: .greatestFiniteMagnitude), options: [.usesLineFragmentOrigin, .usesFontLeading])
                return ceil(size.height)
            }
        }
        var top: CGFloat = 0
        return items.indices.map { index in
            defer {
                // Los puntos sólo ocupan lugar mientras suenan
                if !items[index].isDots || index == current { top += heights[index] + SyncedLyricsView.spacing }
            }
            return top
        }
    }
}

/// Recorrer la letra con la rueda o el trackpad
private final class LyricsBrowsing: ObservableObject {
    @Published private(set) var offset: CGFloat = 0
    @Published private(set) var isBrowsing = false
    var isHovered = false
    private var monitor: Any?
    private var comeBack: DispatchWorkItem?

    func start() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
            guard let self, self.isHovered, event.scrollingDeltaY != 0 else { return event }
            self.scroll(event.hasPreciseScrollingDeltas ? event.scrollingDeltaY : event.scrollingDeltaY * 12)
            return nil
        }
    }

    func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        reset()
    }

    private func scroll(_ delta: CGFloat) {
        isBrowsing = true
        offset += delta
        comeBack?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.reset() }
        comeBack = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5, execute: work)
    }

    func reset() {
        comeBack?.cancel()
        comeBack = nil
        guard isBrowsing || offset != 0 else { return }
        isBrowsing = false
        offset = 0
    }

    deinit { if let monitor { NSEvent.removeMonitor(monitor) } }
}

struct LyricsFadeMask: View {
    var body: some View {
        LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.16),
                               .init(color: .black, location: 0.74), .init(color: .clear, location: 1)],
                       startPoint: .top, endPoint: .bottom)
            // El resalte y el desenfoque se salen un poco a los lados
            .padding(.horizontal, -24)
    }
}
