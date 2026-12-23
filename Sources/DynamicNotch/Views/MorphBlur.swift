import SwiftUI

// MARK: - Desenfoque de transformación (estándar de Dynamic Notch)
//
// Como en la Isla Dinámica: mientras la forma del notch se transforma (abrir/cerrar el reproductor, la
// repisa, una tarjeta, cambiar de actividad), su CONTENIDO se desenfoca un instante y vuelve a enfocarse
// cuando la forma llega a su tamaño. Oculta el contenido "a medio acomodar" y hace que el cambio se sienta
// como una sola masa que se transforma.
//
// Uso (para todo contenido nuevo dentro del notch):
//     contenido.morphBlur(on: claveDelEstado, hold: appState.gestureBlurHold)
// La clave es cualquier valor que cambie cuando cambia lo que muestra el notch. `hold` mantiene el
// desenfoque mientras el usuario desliza en el trackpad: sigue el recorrido de los dedos y, si el gesto ya
// disparó el cambio, se queda hasta que los levanta.

enum MorphBlurMetrics {
    /// Volver a enfocar. Lo que se nota es el último tramo (de 4 pt a 0): con una curva normal pasaba en 6 cuadros y se
    /// sentía a saltos. Ésta suelta rápido el desenfoque fuerte y se toma su tiempo al final.
    static let refocus = Animation.timingCurve(0.12, 0.75, 0.2, 1, duration: 0.46)
    /// Entrar en desenfoque: despacio al principio. Los primeros puntos son los que más se notan, y de golpe era un corte.
    /// Más lento que esto deja ver un instante el contenido viejo y el nuevo encimados
    static let engage = Animation.easeInOut(duration: 0.10)
}

public struct MorphBlurModifier<Key: Equatable>: ViewModifier {
    let key: Key
    let radius: CGFloat
    /// Desenfoque mantenido desde fuera (0…1), p. ej. por un gesto del trackpad en curso
    var hold: CGFloat = 0
    /// Sigue el gesto en curso (GestureFeedback): sólo este modificador se redibuja con cada movimiento
    var followsGesture = false
    @ObservedObject private var gesture = GestureFeedback.shared

    @State private var blur: CGFloat = 0
    @State private var token = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public func body(content: Content) -> some View {
        content
            // Todo lo de adentro se acomoda como una sola pieza. Sin esto cada elemento (carátula, textos, barras) animaba
            // su posición por separado dentro del desenfoque, y con la Mac en bajo consumo caía a ~35 cuadros por segundo
            .geometryGroup()
            .blur(radius: (reduceMotion || !AppState.shared.morphBlurEnabled) ? 0 : max(blur, (followsGesture ? gesture.blurHold : hold) * radius))
            .onChange(of: key) { _, _ in
                guard !reduceMotion, AppState.shared.morphBlurEnabled else { return }
                token += 1
                let current = token
                // Entra rápido (la forma empieza a moverse) y se aclara mientras la forma se asienta
                withAnimation(MorphBlurMetrics.engage) { blur = radius }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.14) {
                    guard current == token else { return }
                    withAnimation(MorphBlurMetrics.refocus) { blur = 0 }
                }
            }
    }
}

public extension View {
    /// Desenfoque breve del contenido durante una transformación del notch (ver MorphBlurModifier)
    /// - hold: desenfoque mantenido (0…1) mientras dura una interacción, p. ej. `AppState.gestureBlurHold`
    func morphBlur<Key: Equatable>(on key: Key, radius: CGFloat = 14, hold: CGFloat = 0) -> some View {
        modifier(MorphBlurModifier(key: key, radius: radius, hold: hold))
    }

    /// Como `morphBlur`, y además se desenfoca siguiendo el gesto del trackpad en curso (GestureFeedback)
    func morphBlurFollowingGesture<Key: Equatable>(on key: Key, radius: CGFloat = 14) -> some View {
        modifier(MorphBlurModifier(key: key, radius: radius, followsGesture: true))
    }
}
