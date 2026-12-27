import SwiftUI

/// Cuánto se ha cerrado la isla al deslizar entre escritorios (ver DesktopSwipe): 0 = como estaba, 1 = del tamaño del notch.
/// Aparte de AppState para que cada paso del gesto (hasta 120 por segundo) sólo mueva los dos modificadores de abajo.
final class IslandFold: ObservableObject {
    static let shared = IslandFold()

    /// Cerrada se recoge hacia la cámara; abierta (reproductor, tarjetas) se desvanece y regresa igual
    enum Style { case fold, fade }

    @Published private(set) var amount: CGFloat = 0
    private var style = Style.fold
    private var veil: DispatchWorkItem?

    private init() {}

    func begin(_ style: Style) { self.style = style }

    /// Un poco de resorte: en un deslizamiento rápido llegan sólo tres o cuatro pasos
    func follow(_ target: CGFloat) {
        set(target, animation: .interactiveSpring(response: 0.12, dampingFraction: 1), duration: 0.05)
    }

    func close() { set(1, animation: .easeOut(duration: 0.13), duration: 0.13) }

    func open() { set(0, animation: AnimationSpeedManager.shared.spring(response: 0.46, dampingFraction: 0.78), duration: 0.22) }

    private func set(_ target: CGFloat, animation: Animation, duration: TimeInterval) {
        guard target != amount else { return }
        if style == .fade {
            amount = target
            NotchWindowManager.shared.setOpacity(1 - target, duration: duration)
            return
        }
        veil?.cancel()
        veil = nil
        if target < 1 { NotchWindowManager.shared.setOpacity(1, duration: 0) }
        withAnimation(animation) { amount = target }
        guard target >= 1 else { return }
        // Ya mide lo mismo que el notch: quitar el dibujo no se nota
        let work = DispatchWorkItem { NotchWindowManager.shared.setOpacity(0, duration: 0.04) }
        veil = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: work)
    }

    /// El reproductor abierto no se deforma: sólo se desvanece
    var foldAmount: CGFloat { style == .fold ? amount : 0 }
}

/// La cápsula se angosta hasta el notch. Con un solo lado abierto, el otro borde no se mueve.
struct FoldIntoNotch: ViewModifier {
    let width: CGFloat
    let notchWidth: CGFloat
    /// > 0: el lado abierto es el derecho
    let side: CGFloat
    @ObservedObject private var fold = IslandFold.shared

    func body(content: Content) -> some View {
        let amount = fold.foldAmount
        let target = width > notchWidth ? notchWidth / width : 1
        content.scaleEffect(x: 1 - (1 - target) * amount, anchor: UnitPoint(x: side > 0 ? 0 : (side < 0 ? 1 : 0.5), y: 0))
    }
}

/// Lo de adentro se apaga antes de que la cápsula termine de cerrarse
struct FoldContent: ViewModifier {
    @ObservedObject private var fold = IslandFold.shared

    func body(content: Content) -> some View {
        let amount = fold.foldAmount
        content.blur(radius: 5 * amount).opacity(max(0, 1 - 1.5 * amount))
    }
}

/// Las bolitas viajan hacia la cámara y quedan debajo de la isla
struct FoldBubbles: ViewModifier {
    let notchHeight: CGFloat
    @ObservedObject private var fold = IslandFold.shared

    func body(content: Content) -> some View {
        let amount = fold.foldAmount
        // Alrededor del centro de la cámara, no del centro de la ventana
        GeometryReader { window in
            content
                .scaleEffect(1 - 0.55 * amount, anchor: UnitPoint(x: 0.5, y: notchHeight / 2 / max(1, window.size.height)))
                .opacity(Double(min(1, 2 - 2 * amount)))
        }
    }
}
