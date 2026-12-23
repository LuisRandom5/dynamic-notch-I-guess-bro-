import Combine
import CoreGraphics
import SwiftUI

/// Lo que cambia con cada movimiento de los dedos durante un gesto (desenfoque mantenido y cierre interactivo).
/// Vive aparte de AppState a propósito: AppState lo observan ~20 vistas, y publicar ahí 120 veces por segundo
/// las recalculaba todas en cada evento del trackpad (el swipe gastaba 40–55 % de CPU y se sentía trabado).
/// Aquí sólo lo observan los dos modificadores que lo dibujan (MorphBlurModifier e InteractiveCollapseScale).
public final class GestureFeedback: ObservableObject {
    public static let shared = GestureFeedback()

    /// Desenfoque mantenido por un gesto del trackpad en curso (0…1)
    @Published public var blurHold: CGFloat = 0
    /// Cierre interactivo (0…1): el reproductor/repisa/tarjeta se encoge hacia el notch siguiendo los dedos
    @Published public var collapseProgress: CGFloat = 0

    /// El gesto ya cerró: tamaño que tenía la isla abierta. Desde ahí la escala del gesto y la contracción de la forma
    /// son un solo movimiento (ver CollapseScaleEffect), en vez de dos opuestos que al principio se cancelaban y
    /// dejaban la isla detenida unos cuadros
    @Published public var committedSize: CGSize?
    /// Durante el relevo entre lo que se va y lo que llega no se ve ninguno de los dos. SwiftUI dibuja lo que se va fuera
    /// del recorte de la isla: si todavía se ve, asoma por un lado
    @Published public var hidesContent = false
    /// El contenido se apaga con el recorrido de los dedos: al soltar casi no queda nada que quitar
    var contentOpacity: Double {
        if hidesContent { return 0 }
        return committedSize != nil ? 1 : 1 - Double(min(1, max(0, (collapseProgress - 0.08) / 0.30)))
    }
    static let handoverTime: TimeInterval = 0.18

    /// Esconde el contenido durante el relevo y luego deja entrar el nuevo
    func beginHandover() {
        hidesContent = true
        DispatchQueue.main.asyncAfter(deadline: .now() + AnimationSpeedManager.shared.adjustedDuration(Self.handoverTime)) {
            withAnimation(.easeOut(duration: 0.2)) { self.hidesContent = false }
        }
    }

    /// Tamaño actual de la isla (lo mantiene al día la vista)
    public var surfaceSize: CGSize = .zero
    /// Velocidad con la que venían los dedos, en recorridos de la contracción por segundo: el resorte arranca con ella
    public var releaseVelocity: Double = 0

    private init() {}

    /// Cuánto encoge el gesto por sí solo al final de su recorrido (más alto que ancho, como si se guardara en la cámara)
    static let shrink = CGSize(width: 0.22, height: 0.52)

    /// Escala en un eje para que el tamaño VISIBLE vaya directo de donde lo dejaron los dedos hasta el del notch.
    /// - surface: tamaño animado de la forma; open y target: de dónde sale y a dónde va
    static func scale(progress: CGFloat, shrink: CGFloat, surface: CGFloat, open: CGFloat?, target: CGFloat) -> CGFloat {
        let held = 1 - shrink * progress
        guard let open, open - target > 1, surface > 1 else { return held }
        let fraction = (open - surface) / (open - target)
        let visible = open * held + (target - open * held) * fraction
        return visible / surface
    }

    /// Recorridos de la contracción por segundo que equivalen a la velocidad de los dedos (en progreso por segundo)
    static func springVelocity(progress: CGFloat, progressPerSecond: Double, open: CGFloat, target: CGFloat) -> Double {
        let remaining = open * (1 - shrink.height * progress) - target
        guard remaining > 1 else { return 0 }
        // Con tope: un flick muy fuerte haría que la isla se pasara de largo y se viera más chica que la cámara
        return min(9, max(0, Double(open * shrink.height / remaining) * progressPerSecond))
    }
}
