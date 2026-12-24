import SwiftUI
import Testing
@testable import DynamicNotch

/// La gota y su cuello, en los instantes en que se notaba el fallo
@Suite struct LiquidContourTests {
    let R: CGFloat = 16

    /// Silueta de una bolita a la derecha para un avance dado (1 = dentro del notch, 0 = en su lugar)
    private func silhouette(_ raw: CGFloat, hangs: Bool) -> (path: Path, geometry: LiquidDropGeometry) {
        let profile = LiquidDropProfile(raw: raw, tuning: .init())
        let resting: CGFloat = 42 // del centro del extremo del notch al de la bolita en reposo
        let geometry = LiquidDropGeometry(
            notchCenterOffset: CGPoint(x: -resting * (1 - profile.travel), y: 0), notchRadius: R, bubbleRadius: R,
            scaleX: profile.scaleX, scaleY: profile.scaleY, notchIsLeading: true, hangsFromTop: hangs)
        let shape = LiquidContourShape(pillRect: geometry.pillRect, cornerRadius: geometry.cornerRadius,
                                       drop: geometry.dropRect)
        return (shape.path(in: CGRect(x: 0, y: 0, width: geometry.size, height: geometry.size)), geometry)
    }

    /// Al nacer (o esperando su turno) la gota no debe asomar: antes se veía un arco negro suelto junto al notch
    @Test(arguments: [true, false]) func nothingShowsBeforeTheDropIsBorn(hangs: Bool) {
        let (path, geometry) = silhouette(1, hangs: hangs)
        #expect(!path.isEmpty)
        #expect(geometry.pillRect.contains(path.boundingRect))
    }

    /// Colgado de la pantalla, el cuello se une al costado recto: a la altura de la esquina no queda un hueco
    @Test func neckFillsTheSquareTopCorner() {
        let (path, geometry) = silhouette(0.5, hangs: true)
        let visibleTop = geometry.pillRect.maxY - 2 * R
        #expect(path.contains(CGPoint(x: geometry.pillRect.maxX - 1.5, y: visibleTop + 1.5)))
        let (capsule, floating) = silhouette(0.5, hangs: false)
        #expect(!capsule.contains(CGPoint(x: floating.pillRect.maxX - 1.5, y: floating.pillRect.minY + 1.5)))
    }

    /// En su lugar ya no hay cuello: queda un hueco limpio entre el notch y la bolita
    @Test func restingBubbleIsDetached() {
        let (path, geometry) = silhouette(0, hangs: true)
        let gap = CGPoint(x: (geometry.pillRect.maxX + geometry.dropRect.minX) / 2, y: geometry.dropRect.midY)
        #expect(!path.contains(gap))
    }
}
