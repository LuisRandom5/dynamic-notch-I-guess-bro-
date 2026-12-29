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

    /// Una canción que suena bajito (o que casi no trae agudos) mueve las barras igual de arriba a abajo
    @Test func everyBarUsesItsWholeRange() {
        var motion = BarMotion(), seen: [[CGFloat]] = []
        for frame in 0..<240 {
            let hit: Float = frame % 15 < 4 ? 1 : 0.25
            seen.append(motion.next([0.4, 0.35, 0.3, 0.25, 0.2, 0.2].map { $0 * hit }, at: Double(frame) / 30))
        }
        for bar in 0..<6 {
            let heights = seen.suffix(120).map { $0[bar] }
            #expect(heights.max()! > 0.85 && heights.min()! < 0.35)
        }
    }

    /// Con los puros graves, las demás acompañan un poco en vez de quedarse muertas
    @Test func noBarStaysDead() {
        var motion = BarMotion(), treble: [CGFloat] = []
        for frame in 0..<120 { treble.append(motion.next([frame % 12 < 5 ? 0.8 : 0.1, 0.5, 0, 0, 0, 0], at: Double(frame) / 30)[5]) }
        #expect(treble.max()! > 0.1)
    }

    @Test func silenceStaysStill() {
        var motion = BarMotion()
        for frame in 0..<60 { #expect(motion.next([0, 0, 0, 0, 0, 0], at: Double(frame) / 30).allSatisfy { $0 == 0 }) }
    }
}
