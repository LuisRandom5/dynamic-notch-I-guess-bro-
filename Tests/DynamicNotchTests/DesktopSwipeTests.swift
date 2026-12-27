import Testing
@testable import DynamicNotch

@Suite struct DesktopSwipeTests {
    /// Valores medidos al deslizar de verdad entre escritorios
    @Test func readsTheGesture() {
        #expect(DesktopSwipe.step(kind: 23, axis: 1, phase: 1) == .began)
        #expect(DesktopSwipe.step(kind: 23, axis: 1, phase: 4) == .landed)
        #expect(DesktopSwipe.step(kind: 23, axis: 1, phase: 8) == .cancelled)
        #expect(DesktopSwipe.step(kind: 23, axis: 2, phase: 1) == nil)
    }

    /// Se cierra al ritmo de los dedos, hacia cualquier lado
    @Test func followsTheFingers() {
        #expect(DesktopSwipe.fold(progress: 0) == 0)
        #expect(abs(DesktopSwipe.fold(progress: -0.14) - 0.5) < 0.001)
        #expect(DesktopSwipe.fold(progress: 0.6) == 1)
    }
}
