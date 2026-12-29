import SwiftUI
import AppKit

/// Aviso de batería en la isla, como el iPhone: la isla se abre a los lados (igual que con los AirPods) y el
/// contenido sale de la cámara hacia afuera. "Cargando" / "Carga completa" a la izquierda; a la derecha el porcentaje y la
/// batería, que se llena con un resorte. (Batería baja es una tarjeta: LowBatteryCardView.)
public struct BatteryNoticePillView: View {
    public enum Kind: Equatable { case charging, fullyCharged }

    let activityId: String
    let kind: Kind
    let label: String
    let labelColor: Color
    let percentage: Int
    let tint: Color
    let wingWidth: CGFloat

    @EnvironmentObject var screenService: ScreenService
    @ObservedObject private var center = ActivityCenter.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var emerged = false
    @State private var fill: CGFloat = 0

    public init(activityId: String, kind: Kind, label: String, labelColor: Color, percentage: Int, tint: Color, wingWidth: CGFloat) {
        self.activityId = activityId
        self.kind = kind
        self.label = label
        self.labelColor = labelColor
        self.percentage = max(0, min(100, percentage))
        self.tint = tint
        self.wingWidth = wingWidth
    }

    /// Ancho de cada ala para que quepan el texto y la batería (el notch o la isla quedan al centro)
    public static func wingWidth(for label: String) -> CGFloat {
        let font = NSFont.systemFont(ofSize: Metrics.labelSize, weight: .semibold)
        let labelWidth = (label as NSString).size(withAttributes: [.font: font]).width
        let batteryWidth: CGFloat = 40 + 6 + Metrics.glyphSize.width + 3
        return ceil(max(84, labelWidth, batteryWidth) + Metrics.edgePadding + 8)
    }

    private enum Metrics {
        static let labelSize: CGFloat = 13
        static let edgePadding: CGFloat = 16
        static let glyphSize = CGSize(width: 26, height: 13)
    }

    private var isDismissing: Bool { center.dismissingActivityId == activityId }
    private var shown: Bool { emerged && !isDismissing }

    public var body: some View {
        let geometry = screenService.currentGeometry
        HStack(spacing: 0) {
            Text(label)
                .font(.system(size: Metrics.labelSize, weight: .semibold))
                .foregroundColor(labelColor)
                .lineLimit(1)
                .fixedSize()
                .modifier(EmergeFromCamera(shown: shown, towardLeading: true))
                .padding(.leading, Metrics.edgePadding)
                .frame(width: wingWidth, height: geometry.height, alignment: .leading)

            Color.clear.frame(width: geometry.width, height: geometry.height)

            HStack(spacing: 6) {
                Text("\(percentage)%")
                    .font(.system(size: Metrics.labelSize, weight: .semibold))
                    .monospacedDigit()
                    .foregroundColor(tint)
                IPhoneBatteryGlyph(level: fill, tint: tint, size: Metrics.glyphSize)
            }
            .fixedSize()
            .modifier(EmergeFromCamera(shown: shown, towardLeading: false))
            .padding(.trailing, Metrics.edgePadding)
            .frame(width: wingWidth, height: geometry.height, alignment: .trailing)
        }
        .frame(width: geometry.width + wingWidth * 2, height: geometry.height)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(label), \(percentage) por ciento")
        .onAppear(perform: animateIn)
    }

    private func animateIn() {
        let level = max(0.06, CGFloat(percentage) / 100)
        guard !reduceMotion else {
            emerged = true
            fill = level
            return
        }
        // La isla se está abriendo: el contenido sale de la cámara un instante después
        withAnimation(.spring(response: 0.46, dampingFraction: 0.74).delay(0.08)) { emerged = true }
        withAnimation(.spring(response: 0.75, dampingFraction: 0.84).delay(0.22)) { fill = level }
    }
}

/// El contenido del ala nace junto a la cámara (desenfocado y chico) y se desliza hacia su lado
private struct EmergeFromCamera: ViewModifier {
    let shown: Bool
    let towardLeading: Bool

    func body(content: Content) -> some View {
        content
            .opacity(shown ? 1 : 0)
            .blur(radius: shown ? 0 : 5)
            .scaleEffect(shown ? 1 : 0.72, anchor: towardLeading ? .trailing : .leading)
            .offset(x: shown ? 0 : (towardLeading ? 22 : -22))
    }
}

/// Batería como la que dibuja el iPhone en la isla: sin contorno, del color del aviso en oscuro y con lo cargado encima
public struct IPhoneBatteryGlyph: View {
    let level: CGFloat
    let tint: Color
    let size: CGSize

    public init(level: CGFloat, tint: Color, size: CGSize = CGSize(width: 25, height: 12)) {
        self.level = level
        self.tint = tint
        self.size = size
    }

    public var body: some View {
        HStack(spacing: 1.2) {
            ZStack(alignment: .leading) {
                Rectangle().fill(tint.opacity(0.36))
                Rectangle().fill(tint).frame(width: size.width * min(1, max(0, level)))
            }
            .frame(width: size.width, height: size.height)
            .clipShape(RoundedRectangle(cornerRadius: size.height * 0.34, style: .continuous))
            UnevenRoundedRectangle(bottomTrailingRadius: 1.6, topTrailingRadius: 1.6, style: .continuous)
                .fill(tint.opacity(level >= 0.995 ? 1 : 0.36))
                .frame(width: 1.8, height: size.height * 0.36)
        }
    }
}
