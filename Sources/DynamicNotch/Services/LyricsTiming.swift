import Foundation

/// Qué parte de la letra va sonando. Las letras gratuitas traen sólo el segundo en que empieza cada línea, así que el
/// avance dentro de ella se calcula con el ritmo al que se canta ESTA canción; si traen el tiempo de cada palabra, se usa.
enum LyricsTiming {
    /// Lo que ocupa un lugar en la columna: una línea, o los puntos de una parte sin voz
    struct Item: Identifiable, Equatable {
        /// Lugar de la línea en la letra; nil = puntos
        let line: Int?
        let start: TimeInterval
        let end: TimeInterval
        var id: String { line.map { "linea-\($0)" } ?? "puntos-\(start)" }
        var isDots: Bool { line == nil }
    }

    /// Sin voz al menos este tiempo: aparecen los puntos
    static let dotsAfter: TimeInterval = 5

    static func items(_ lines: [LyricLine]) -> [Item] {
        guard let first = lines.first else { return [] }
        let pace = pace(lines)
        var result: [Item] = []
        if first.timestamp > 3 { result.append(Item(line: nil, start: 0, end: first.timestamp)) }
        for (index, line) in lines.enumerated() {
            let next = index + 1 < lines.count ? lines[index + 1].timestamp : nil
            let end = line.timestamp + sungTime(line, next: next, pace: pace)
            result.append(Item(line: index, start: line.timestamp, end: end))
            if let next, next - end >= dotsAfter { result.append(Item(line: nil, start: end + 0.4, end: next)) }
        }
        return result
    }

    /// El que va sonando; nil antes del primero
    static func current(_ items: [Item], at position: TimeInterval) -> Int? {
        items.lastIndex { $0.start <= position }
    }

    private static func letters(_ text: String) -> Int { text.filter { !$0.isWhitespace }.count }

    /// Segundos por letra. La mediana: los versos seguidos mandan y las pausas largas no la estiran.
    static func pace(_ lines: [LyricLine]) -> TimeInterval {
        let paces = zip(lines, lines.dropFirst()).compactMap { line, next -> Double? in
            let gap = (line.end ?? next.timestamp) - line.timestamp, count = letters(line.text)
            return gap > 0.3 && gap < 8 && count > 3 ? gap / Double(count) : nil
        }.sorted()
        guard !paces.isEmpty else { return 0.085 }
        return min(0.22, max(0.035, paces[paces.count / 2]))
    }

    static func sungTime(_ line: LyricLine, next: TimeInterval?, pace: TimeInterval) -> TimeInterval {
        if let end = line.end, end > line.timestamp { return end - line.timestamp }
        // Un poco menos que el hueco: la línea termina de llenarse justo antes de que entre la siguiente
        let room = next.map { max(0.2, ($0 - line.timestamp) * 0.94) } ?? .infinity
        let last = line.words.last.map { $0.timestamp - line.timestamp + 0.5 } ?? 0
        return min(room, max(0.6, last, Double(letters(line.text)) * pace * 1.05))
    }

    /// 0…1: hasta qué letra va
    static func progress(_ line: LyricLine, in item: Item, at position: TimeInterval) -> Double {
        guard position > item.start else { return 0 }
        guard position < item.end, item.end > item.start else { return 1 }
        guard line.words.count > 1 else { return (position - item.start) / (item.end - item.start) }
        let total = Double(line.words.reduce(0) { $0 + $1.text.count })
        guard total > 0 else { return 1 }
        var before = 0.0
        for (index, word) in line.words.enumerated() {
            let end = index + 1 < line.words.count ? line.words[index + 1].timestamp : item.end
            if position < end {
                let inside = max(0, position - word.timestamp) / max(0.05, end - word.timestamp)
                return (before + inside * Double(word.text.count)) / total
            }
            before += Double(word.text.count)
        }
        return 1
    }
}
