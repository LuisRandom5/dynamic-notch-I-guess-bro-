import Foundation

/// Lo que hace que las barras se muevan como las del iPhone: cada una usa todo su recorrido. El sonido real casi nunca llena una
/// banda (los agudos apenas se levantaban), así que cada barra aprende qué tan fuerte y qué tan bajo suena lo suyo en los
/// últimos segundos y se estira a eso. En silencio no se estira nada.
struct BarMotion {
    private var peaks: [CGFloat] = []
    private var lows: [CGFloat] = []
    private var last: TimeInterval?

    /// Lo mínimo para considerar que hay algo que estirar: abajo de esto es ruido, no música
    static let quietest: CGFloat = 0.15

    /// De 0 a 1 cada una
    mutating func next(_ levels: [Float], at time: TimeInterval) -> [CGFloat] {
        let levels = levels.map { CGFloat(min(1, max(0, $0))) }
        if peaks.count != levels.count {
            peaks = levels
            lows = levels.map { _ in 0 }
        }
        let step = last.map { min(0.2, max(0, time - $0)) } ?? 0
        last = time
        let forget = CGFloat(exp(-step / 4)), rise = CGFloat(1 - exp(-step / 2.5))
        var bars = levels.indices.map { index -> CGFloat in
            let level = levels[index]
            peaks[index] = max(level, peaks[index] * forget)
            // Lo bajo sube despacio: en una canción siempre fuerte, el recorrido se abre entre golpe y golpe
            lows[index] = min(level, lows[index] + (level - lows[index]) * rise)
            let floor = lows[index] * 0.85
            let x = min(1, max(0, (level - floor) / max(Self.quietest, (peaks[index] - floor) * 0.94)))
            // El golpe llega arriba y lo suave casi no se levanta; en los graves, más
            return pow(x, index <= 1 ? 1.9 : 1.55)
        }
        // Ninguna se queda muerta mientras las demás bailan (hay canciones sin nada de agudos)
        let together = bars.reduce(0, +) / CGFloat(max(1, bars.count))
        for index in bars.indices {
            let sway = 0.62 + 0.38 * sin(time * (6.4 + Double(index) * 0.9) + Double(index) * 1.9)
            bars[index] = max(bars[index], together * 0.62 * CGFloat(sway))
        }
        return bars
    }

    /// Los graves pasan un poco de las demás
    static func ceiling(bar: Int) -> CGFloat { bar == 0 ? 1.16 : (bar == 1 ? 1.08 : 1) }
}
