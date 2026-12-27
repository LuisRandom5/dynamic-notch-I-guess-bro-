import AppKit
import SwiftUI

/// De qué color van las barras (y el borde, si se eligió de color) según la portada: su color que más llama la atención y,
/// si tiene otro bien distinto, los dos. Una portada blanca, negra o gris da barras blancas.
///
/// Antes era el promedio de toda la portada con la intensidad subida a la fuerza: el promedio de una blanca trae una pizca
/// de cualquier color, y al subirla salían barras verdes que no estaban en ningún lado.
enum ArtworkPalette {
    struct Pixel { var red: Double, green: Double, blue: Double }

    struct Tone: Equatable {
        /// 0…1
        var hue: Double, saturation: Double, brightness: Double
        var color: Color { Color(hue: hue, saturation: saturation, brightness: brightness) }
    }

    static let neutral = [Tone(hue: 0, saturation: 0, brightness: 0.96), Tone(hue: 0, saturation: 0, brightness: 0.68)]
    /// Con menos color que esto se toma por blanco y negro
    static let minimumColorShare = 0.05
    private static let bins = 24

    static func colors(_ pixels: [Pixel]) -> [Tone] {
        var weight = [Double](repeating: 0, count: bins)
        var tones = [[(tone: Tone, weight: Double)]](repeating: [], count: bins)
        var colored = 0
        for pixel in pixels {
            let tone = tone(of: pixel)
            guard tone.saturation > 0.2, tone.brightness > 0.18 else { continue }
            colored += 1
            let bin = min(bins - 1, Int(tone.hue * Double(bins)))
            let vividness = tone.saturation * tone.brightness
            weight[bin] += vividness
            tones[bin].append((tone, vividness))
        }
        guard Double(colored) >= Double(max(1, pixels.count)) * minimumColorShare else { return neutral }
        // Un color puede caer entre dos casillas
        let around = (0..<bins).map { weight[$0] + 0.6 * (weight[($0 + 1) % bins] + weight[($0 + bins - 1) % bins]) }
        guard let first = around.indices.max(by: { around[$0] < around[$1] }) else { return neutral }
        let main = visible(average(of: first, in: tones))
        // Otro color sólo si pesa y es de verdad distinto (60° o más)
        let second = around.indices.filter { distance($0, first) >= bins / 6 }.max { around[$0] < around[$1] }
        if let second, around[second] >= around[first] * 0.45 { return [main, visible(average(of: second, in: tones))] }
        return [main, Tone(hue: main.hue, saturation: min(1, main.saturation * 1.08), brightness: main.brightness * 0.74)]
    }

    private static func distance(_ a: Int, _ b: Int) -> Int { min(abs(a - b), bins - abs(a - b)) }

    /// En vector: el rojo está a los dos lados del 0 y un promedio simple de sus tonos da turquesa
    private static func average(of bin: Int, in tones: [[(tone: Tone, weight: Double)]]) -> Tone {
        var x = 0.0, y = 0.0, saturation = 0.0, brightness = 0.0, total = 0.0
        for index in [bin, (bin + 1) % bins, (bin + bins - 1) % bins] {
            for (tone, weight) in tones[index] {
                x += cos(tone.hue * 2 * .pi) * weight
                y += sin(tone.hue * 2 * .pi) * weight
                saturation += tone.saturation * weight
                brightness += tone.brightness * weight
                total += weight
            }
        }
        guard total > 0 else { return neutral[0] }
        let angle = atan2(y, x) / (2 * .pi)
        return Tone(hue: angle < 0 ? angle + 1 : angle, saturation: saturation / total, brightness: brightness / total)
    }

    /// Que se lea sobre negro sin inventar color: sólo se aclara
    private static func visible(_ tone: Tone) -> Tone {
        Tone(hue: tone.hue, saturation: min(0.92, tone.saturation), brightness: max(0.82, tone.brightness))
    }

    static func tone(of pixel: Pixel) -> Tone {
        var hue: CGFloat = 0, saturation: CGFloat = 0, brightness: CGFloat = 0
        NSColor(deviceRed: pixel.red, green: pixel.green, blue: pixel.blue, alpha: 1)
            .getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: nil)
        return Tone(hue: Double(hue), saturation: Double(saturation), brightness: Double(brightness))
    }
}
