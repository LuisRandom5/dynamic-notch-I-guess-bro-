import CoreGraphics
import Testing
@testable import DynamicNotch

/// Al soltar el swipe de cierre, lo que se ve tiene que seguir encogiéndose desde donde lo dejaron los dedos
@Suite struct InteractiveCloseTests {
    private let open: CGFloat = 196, target: CGFloat = 32, shrink = GestureFeedback.shrink.height

    private func visible(_ progress: CGFloat, _ fraction: CGFloat) -> CGFloat {
        let surface = open + (target - open) * fraction
        return surface * GestureFeedback.scale(progress: progress, shrink: shrink, surface: surface, open: open, target: target)
    }

    @Test func continuesFromTheFingersWithoutStoppingOrGrowing() {
        for progress in stride(from: CGFloat(0), through: 1, by: 0.1) {
            #expect(abs(visible(progress, 0) - open * (1 - shrink * progress)) < 0.001)
            #expect(abs(visible(progress, 1) - target) < 0.001)
            var last = visible(progress, 0)
            for step in 1...50 {
                let now = visible(progress, CGFloat(step) / 50)
                #expect(now < last)
                last = now
            }
        }
    }

    @Test func withoutCommitItJustFollowsTheFingers() {
        #expect(GestureFeedback.scale(progress: 0.5, shrink: 0.52, surface: 196, open: nil, target: 196) == 0.74)
        // Reabierta a medio cierre: ya no hay contracción que seguir
        #expect(GestureFeedback.scale(progress: 0.5, shrink: 0.52, surface: 100, open: 196, target: 196) == 0.74)
    }

    @Test func velocityIsBounded() {
        #expect(GestureFeedback.springVelocity(progress: 0.5, progressPerSecond: 0, open: 196, target: 32) == 0)
        #expect(GestureFeedback.springVelocity(progress: 0.5, progressPerSecond: -4, open: 196, target: 32) == 0)
        #expect(GestureFeedback.springVelocity(progress: 0.5, progressPerSecond: 100, open: 196, target: 32) == 9)
        #expect(GestureFeedback.springVelocity(progress: 1, progressPerSecond: 3, open: 40, target: 32) == 0)
    }
}
