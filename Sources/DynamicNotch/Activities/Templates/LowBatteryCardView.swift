import SwiftUI

/// Batería baja como en el iPhone (iOS 26): la isla crece hacia abajo; a la izquierda cuánto queda y a la derecha una batería
/// roja de la que sale un anillo, como un radar. Al tocarla se activa el Modo de bajo consumo y todo se vuelve amarillo.
struct LowBatteryCardView: View {
    static let activityId = "low_battery"

    let percentage: Int
    let onTap: () -> Void

    @EnvironmentObject private var screenService: ScreenService
    @ObservedObject private var center = ActivityCenter.shared
    @ObservedObject private var power = LowPowerMode.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var emerged = false

    private var shown: Bool { emerged && center.dismissingActivityId != Self.activityId }

    var body: some View {
        Button(action: onTap) {
            VStack(spacing: 0) {
                Color.clear.frame(height: screenService.currentGeometry.height)
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(power.isOn ? L("Modo de bajo consumo") : L("Batería baja"))
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(.white)
                        Text(detail)
                            .font(.system(size: 14))
                            .foregroundStyle(.white.opacity(0.6))
                    }
                    .contentTransition(.opacity)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .modifier(CardEmerge(shown: shown, delay: 0.12, anchor: .topTrailing))
                    Spacer(minLength: 0)
                    LowBatteryBadge(level: CGFloat(percentage) / 100, isLowPower: power.isOn, isPulsing: shown && !reduceMotion)
                        .frame(width: 88)
                        .modifier(CardEmerge(shown: shown, delay: 0.06, anchor: .topLeading))
                }
                .padding(.leading, 24)
                .padding(.trailing, 13)
                .frame(maxHeight: .infinity)
                .padding(.bottom, 5)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .animation(.easeInOut(duration: 0.4), value: power.isOn)
        .onAppear { emerged = true }
        .accessibilityLabel("\(L("Batería baja")), \(percentage) %")
        .accessibilityHint(power.isOn ? "" : L("Activa el Modo de bajo consumo"))
    }

    private var detail: String {
        if power.isTurningOn { return L("Activando…") }
        return power.isOn ? L("Activado") : String(format: L("Queda %d %% de batería"), percentage)
    }
}

private struct CardEmerge: ViewModifier {
    let shown: Bool
    let delay: Double
    let anchor: UnitPoint
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .opacity(shown ? 1 : 0)
            .blur(radius: shown || reduceMotion ? 0 : 6)
            .scaleEffect(shown || reduceMotion ? 1 : 0.6, anchor: anchor)
            .animation(shown ? .spring(response: 0.5, dampingFraction: 0.72).delay(delay) : .easeOut(duration: 0.12), value: shown)
    }
}

/// La batería dentro de su píldora. Medidas y tiempos tomados del iPhone; todo es proporcional al ancho.
struct LowBatteryBadge: View {
    let level: CGFloat
    let isLowPower: Bool
    let isPulsing: Bool
    @State private var start = Date()

    private static let design = CGSize(width: 191, height: 127)

    private enum Tone {
        static let pill = Color(red: 0.165, green: 0.071, blue: 0.071)
        static let body = Color(red: 0.45, green: 0.153, blue: 0.153)
        static let red = Color(red: 0.94, green: 0.345, blue: 0.355)
        static let bright = Color(red: 0.96, green: 0.63, blue: 0.655)
        static let yellow = Color(red: 0.96, green: 0.757, blue: 0.337)
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 60, paused: !isPulsing || isLowPower)) { context in
            drawing(LowBatteryPulse.at(isPulsing && !isLowPower ? context.date.timeIntervalSince(start) : -1))
        }
        .aspectRatio(Self.design.width / Self.design.height, contentMode: .fit)
        .onAppear { start = Date().addingTimeInterval(0.55) } // el primer anillo sale ya con la tarjeta abierta
    }

    private func drawing(_ pulse: LowBatteryPulse) -> some View {
        GeometryReader { geo in
            let u = geo.size.width / Self.design.width
            let bar = max(15, 79 * min(1, level))
            // Esquina de arriba a la izquierda de la batería dentro de la píldora
            let origin = CGPoint(x: 44, y: 37)
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 62 * u, style: .continuous)
                    .fill(isLowPower ? Tone.yellow : Tone.pill)
                RoundedRectangle(cornerRadius: 16 * u, style: .continuous)
                    .fill(isLowPower ? .black : Tone.body)
                    .frame(width: 97 * u, height: 53 * u)
                    .offset(x: origin.x * u, y: origin.y * u)
                UnevenRoundedRectangle(bottomTrailingRadius: 6 * u, topTrailingRadius: 6 * u, style: .continuous)
                    .fill(isLowPower ? .black : Tone.body)
                    .frame(width: 6 * u, height: 19 * u)
                    .offset(x: (origin.x + 102) * u, y: (origin.y + 17) * u)
                Capsule(style: .continuous)
                    .strokeBorder(Tone.red, lineWidth: 3.2 * u)
                    .frame(width: pulse.width * u, height: pulse.height * u)
                    .position(x: (origin.x + 9 + bar / 2) * u, y: (origin.y + 26.5) * u)
                    .opacity(pulse.ring)
                RoundedRectangle(cornerRadius: 7 * u, style: .continuous)
                    .fill(isLowPower ? Tone.yellow : Tone.red)
                    .overlay { RoundedRectangle(cornerRadius: 7 * u, style: .continuous).fill(Tone.bright).opacity(isLowPower ? 0 : pulse.glow) }
                    .frame(width: (isLowPower ? bar + 3 : bar) * u, height: 37 * u)
                    .offset(x: (origin.x + 9) * u, y: (origin.y + 8) * u)
            }
        }
    }
}

/// Un latido del radar: el anillo sale de la carga que queda, crece hasta volverse círculo y se apaga
struct LowBatteryPulse: Equatable {
    static let period = 2.05
    static let ringTime = 1.45

    var width: CGFloat = 18
    var height: CGFloat = 38
    var ring: Double = 0
    /// Cuánto se aclara la carga mientras sale el anillo
    var glow: Double = 0

    static func at(_ time: TimeInterval) -> LowBatteryPulse {
        guard time >= 0 else { return LowBatteryPulse() }
        let t = time.truncatingRemainder(dividingBy: period)
        var pulse = LowBatteryPulse()
        let x = min(1, t / ringTime), grown = 1 - pow(1 - x, 1.5)
        pulse.width = 18 + 78 * grown
        pulse.height = 38 + 57 * grown
        pulse.ring = t < 0.65 ? min(1, t / 0.15) : pow(max(0, 1 - (t - 0.65) / (ringTime - 0.65)), 1.4)
        pulse.glow = t < 0.9 ? min(1, t / 0.2) : max(0, 1 - (t - 0.9) / 0.6)
        return pulse
    }
}
