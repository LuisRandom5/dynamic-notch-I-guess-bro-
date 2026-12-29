import Foundation

/// Del sonido a las seis barras, como en la Isla Dinámica del iPhone. No es un ecualizador cualquiera:
/// - Todas comparten UNA escala, la de lo más fuerte de la canción. Lo que suena bajito se queda en puntito; no se estira.
/// - De izquierda a derecha: bombo, bajo, voz grave, voz, tarola y platillos. La del bajo rara vez pasa de la mitad.
/// - Suben y bajan igual de rápido (unas 7 centésimas), sin pasarse ni rebotar.
///
/// Las bandas y los ajustes de cada barra son las medidas publicadas en vorssaint/vorssaint-utils#3752 (GPL-3.0), hechas
/// alineando grabaciones de un iPhone con las mismas canciones; el tamaño y el ritmo se comprobaron aparte, cuadro por cuadro,
/// en un video de un iPhone 15.
struct IslandSpectrum {
    static let edges: [Double] = [20, 100, 200, 560, 1_600, 4_500, 16_000]
    /// Lo que se le quita a cada banda (dB): la música trae mucha más energía abajo que arriba
    private static let gains: [Double] = [-14, -27.5, -11.5, -7.75, -3.25, -4.5]
    /// Cuánto se mueve cada barra respecto a la escala, y desde dónde
    private static let stretch: [Double] = [1.4, 1.32, 1.51, 1.42, 1.52, 1.57]
    private static let shift: [Double] = [-0.34, -0.055, -0.37, -0.325, -0.41, -0.415]

    /// De lo más bajo a lo más alto de la escala (dB)
    private static let span = 44.0
    private static let headroom = 2.0
    /// Lo más fuerte de una canción a volumen normal, y desde cuánto menos se considera que le bajaste
    private static let usualPeak = -20.0
    private static let usualRange = 6.0
    /// Vueltas por segundo del resorte de las barras
    private static let springHz = 12.7

    private var peak = usualPeak
    private var held = [Double](repeating: 0, count: 6)
    private var positions = [Double](repeating: 0, count: 6)
    private var speeds = [Double](repeating: 0, count: 6)
    /// Dónde ha andado cada barra en el último instante
    private var usual: [Double]?

    /// Energía de cada banda en dB (respecto al máximo digital). `magnitudes`: la mitad útil del espectro
    static func decibels(magnitudes: [Float], sampleRate: Double) -> [Double] {
        let binWidth = sampleRate / Double(magnitudes.count * 2)
        var next = 1 // el 0 no es sonido
        return (0..<6).map { band in
            let start = max(next, Int(edges[band] / binWidth)), end = max(start + 1, Int(edges[band + 1] / binWidth))
            next = end
            guard start < magnitudes.count else { return -.infinity }
            let power = magnitudes[start..<min(end, magnitudes.count)].reduce(0.0) { $0 + Double($1) * Double($1) }
            return power > 0 ? 10 * log10(power) + gains[band] : -.infinity
        }
    }

    /// Alturas de 0 a 1 después de `step` segundos. `punch`: cuánto exagerar (0 = tal cual el iPhone)
    mutating func next(_ decibels: [Double], step: Double, punch: Double = 0) -> [Float] {
        let targets = punched(targets(decibels, step: step), step: step, by: punch)
        let omega = 2 * Double.pi * Self.springHz, pieces = max(4, Int(step / 0.004)), dt = step / Double(pieces)
        for bar in 0..<6 {
            // Un cambio menor a un pixel no la mueve: una nota sostenida se queda quieta
            let target = targets[bar]
            held[bar] = target <= 0 || target >= 1 ? target : min(target + 0.025, max(target - 0.025, held[bar]))
            for _ in 0..<pieces {
                speeds[bar] += ((held[bar] - positions[bar]) * omega * omega - speeds[bar] * 2 * omega) * dt
                positions[bar] += speeds[bar] * dt
            }
        }
        return positions.map { Float(min(1, max(0, $0))) }
    }

    /// Exagera los golpes y las caídas: aleja cada barra de donde venía andando. No la estira (la que suena bajito sigue
    /// chiquita), y al bajo se le exagera menos porque en el iPhone casi no se luce.
    private mutating func punched(_ targets: [Double], step: Double, by punch: Double) -> [Double] {
        var usual = usual ?? targets
        let follow = 1 - exp(-step / 0.7)
        let result = (0..<6).map { bar -> Double in
            usual[bar] += (targets[bar] - usual[bar]) * follow
            guard targets[bar] > 0 else { return 0 }
            return min(1, max(0, targets[bar] + punch * (bar == 1 ? 0.6 : 1) * (targets[bar] - usual[bar])))
        }
        self.usual = usual
        return result
    }

    /// Dónde queda cada banda en la escala de la canción
    mutating func targets(_ decibels: [Double], step: Double) -> [Double] {
        if let loudest = decibels.max(), loudest > -80 {
            // Lo más fuerte sube al instante y baja despacio, para que una estrofa tranquila no se vea como el coro
            let ease = (peak > Self.usualPeak ? 4 : 0.5) * step
            let top = loudest >= Self.usualPeak - Self.usualRange ? max(Self.usualPeak, loudest) : loudest
            peak = max(top, peak - ease)
        }
        let bottom = peak + Self.headroom - Self.span
        return (0..<6).map { bar in
            guard decibels[bar] > -80 else { return 0 }
            return min(1, Self.softFloor(Self.shift[bar] + Self.stretch[bar] * (decibels[bar] - bottom) / Self.span))
        }
    }

    /// Lo casi inaudible levanta la barra apenas tantito, en vez de cortarse de golpe
    static func softFloor(_ place: Double) -> Double {
        let bend = 0.6
        if place >= bend { return place }
        return place <= -bend ? 0 : (place + bend) * (place + bend) / (4 * bend)
    }
}

/// Forma de las barras del iPhone, en puntitos: van a la misma distancia y engordan al crecer
enum IslandBarShape {
    static let pitch: CGFloat = 2.13
    static let widest: CGFloat = 1.44

    static func width(height: CGFloat, dot: CGFloat, tallest: CGFloat) -> CGFloat {
        guard tallest > dot else { return dot }
        // Casi todo el grosor lo gana en los primeros dos tercios
        let rest = 1 - min(1, max(0, (height - dot) / (tallest - dot)))
        return dot * (1 + (widest - 1) * (1 - rest * rest))
    }

    static func rowWidth(dot: CGFloat, count: Int) -> CGFloat { dot * (widest + CGFloat(count - 1) * pitch) }
}
