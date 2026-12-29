import Foundation
import Testing
@testable import DynamicNotch

@Suite struct LiveAudioDemandTests {
    private func needed(_ hasBars: Bool, asleep: Bool = false, locked: Bool = false, hidden: Bool = false) -> Bool {
        LiveAudioDemand.isNeeded(hasBars: hasBars, isAsleep: asleep, isLocked: locked, isIslandHidden: hidden)
    }

    /// Sin barras a la vista (p. ej. en Safari, con la pura portada) no se escucha nada
    @Test func onlyListensWhenBarsAreVisible() {
        #expect(needed(true))
        #expect(!needed(false))
        #expect(!needed(true, asleep: true))
        #expect(!needed(true, hidden: true))
        #expect(!needed(true, locked: true)) // con la Mac bloqueada, nunca
    }
}

/// Lo que se midió en un iPhone (ver IslandSpectrum)
@Suite struct IslandSpectrumTests {
    /// Deja correr un sonido fijo y dice dónde quedan las barras
    private func settle(_ decibels: [Double], seconds: Double = 1, spectrum: inout IslandSpectrum) -> [Float] {
        var bars: [Float] = []
        for _ in 0..<Int(seconds * 90) { bars = spectrum.next(decibels, step: 1.0 / 90) }
        return bars
    }

    /// Un tono entra en su barra y no en las demás
    @Test func eachBarHasItsBand() {
        for (bar, hertz) in [(0, 60.0), (1, 150), (2, 350), (3, 1_000), (4, 3_000), (5, 9_000)] {
            var magnitudes = [Float](repeating: 0, count: 2048)
            magnitudes[Int(hertz / (48_000 / 4096.0))] = 0.3
            let decibels = IslandSpectrum.decibels(magnitudes: magnitudes, sampleRate: 48_000)
            #expect(decibels.indices.filter { decibels[$0] > -80 } == [bar])
        }
    }

    /// En el bombo sube la primera hasta arriba y lo que suena bajito se queda corto: no se estira cada una por su lado
    @Test func theyShareOneScale() {
        var spectrum = IslandSpectrum()
        let kick = settle([-18, -40, -38, -38, -36, -58], spectrum: &spectrum)
        #expect(kick[0] > 0.95 && kick[1] < 0.6 && kick[2] < 0.7 && kick[5] < 0.2)
    }

    /// Sube y baja en menos de una décima, igual de rápido, y sin pasarse
    @Test func risesAndFallsAtTheSamePace() {
        var spectrum = IslandSpectrum()
        let low = [-60.0, -60, -60, -60, -60, -60], high = [-18.0, -60, -60, -60, -60, -60]
        _ = settle(high, spectrum: &spectrum)
        let floor = settle(low, spectrum: &spectrum)[0]
        var up = 0, down = 0, top: Float = 0
        while top < 0.9, up < 90 { top = spectrum.next(high, step: 1.0 / 90)[0]; up += 1 }
        #expect(settle(high, spectrum: &spectrum)[0] <= 1)
        var value: Float = 1
        while value > floor + 0.1, down < 90 { value = spectrum.next(low, step: 1.0 / 90)[0]; down += 1 }
        #expect(up <= 9 && down <= 9 && abs(up - down) <= 2)
    }

    /// Si le bajas al volumen, en unos segundos vuelven a llenarse; en silencio son puntitos
    @Test func followsTheVolumeButNotSilence() {
        var spectrum = IslandSpectrum()
        let song = [-20.0, -34, -30, -30, -28, -36]
        let loud = settle(song, spectrum: &spectrum)
        let quiet = song.map { $0 - 14 }
        let before = settle(quiet, seconds: 0.3, spectrum: &spectrum), after = settle(quiet, seconds: 40, spectrum: &spectrum)
        #expect(before[0] < loud[0] - 0.2 && after[0] > loud[0] - 0.1)
        #expect(settle([Double](repeating: -.infinity, count: 6), spectrum: &spectrum).allSatisfy { $0 < 0.01 })
    }

    /// Exageradas se mueven más, pero la que casi no suena no crece y lo sostenido se queda en su lugar
    @Test func punchExaggeratesHitsOnly() {
        func swing(_ punch: Double) -> (loud: Float, faint: Float, steady: Float) {
            var spectrum = IslandSpectrum(), bars: [[Float]] = []
            for frame in 0..<540 {
                let hit = frame % 45 < 12
                bars.append(spectrum.next([-20, -60, hit ? -28 : -38, -34, -60, hit ? -56 : -60], step: 1.0 / 90, punch: punch))
            }
            let last = bars.suffix(180)
            func range(_ bar: Int) -> Float { last.map { $0[bar] }.max()! - last.map { $0[bar] }.min()! }
            return (range(2), last.map { $0[5] }.max()!, last.last![3])
        }
        let plain = swing(0), strong = swing(1.1)
        #expect(strong.loud > plain.loud * 1.4)
        #expect(strong.faint < 0.25)
        #expect(abs(strong.steady - plain.steady) < 0.03)
    }

    @Test func barsWidenAsTheyGrow() {
        #expect(IslandBarShape.width(height: 2, dot: 2, tallest: 18) == 2)
        #expect(abs(IslandBarShape.width(height: 18, dot: 2, tallest: 18) - 2.88) < 0.001)
        #expect(IslandBarShape.width(height: 18, dot: 2, tallest: 18) < 2 * IslandBarShape.pitch) // nunca se tocan
    }
}
