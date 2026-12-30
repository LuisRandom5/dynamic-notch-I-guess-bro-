import SwiftUI

/// Audífonos o bocina de otra marca al conectarse: el dibujo entra con su propia animación y luego la batería, si la dicen.
/// Todo se dibuja sin fondo, sobre el vidrio de la isla. La animación corre una vez: en reposo no gasta nada.
struct HeadphonesCardView: View {
    let state: AirPodsActivityState
    let accessory: HeadphoneAccessory

    var body: some View {
        IslandExpandedTemplate {
            EmptyView()
        } trailing: {
            EmptyView()
        } center: {
            HeadphonesCardTitle(state: state)
        } bottom: {
            VStack(spacing: 8) {
                HeadphonesArt(accessory: accessory)
                    .scaleEffect(0.84)
                    .frame(height: 54)
                battery
                    .frame(height: 16)
            }
            .frame(maxWidth: .infinity)
            .padding(.bottom, 4)
            .animation(.easeInOut(duration: 0.3), value: state)
        }
    }

    @ViewBuilder
    private var battery: some View {
        if state.leftPercent != nil || state.rightPercent != nil {
            HStack(spacing: 16) {
                level(state.leftPercent, label: L("Izq."))
                level(state.casePercent, label: L("Estuche"))
                level(state.rightPercent, label: L("Der."))
            }
            .transition(.opacity)
        } else if state.isBatteryKnown {
            level(state.batteryLevel, label: L("Batería"))
                .transition(.opacity)
        } else {
            Label(L("Conectado"), systemImage: "checkmark.circle.fill")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(DesignTokens.green)
                .clearCardShadow()
                .transition(.opacity)
        }
    }

    @ViewBuilder
    private func level(_ value: Int?, label: String) -> some View {
        if let value {
            HStack(spacing: 4) {
                Text(label).foregroundStyle(.white.opacity(0.7))
                Text("\(value)%")
                    .foregroundStyle(value <= 20 ? DesignTokens.red : .white)
                    .monospacedDigit()
            }
            .font(.system(size: 12, weight: .semibold, design: .rounded))
            .clearCardShadow()
        }
    }
}

/// Nombre y modelo, igual para los AirPods y las otras marcas
struct HeadphonesCardTitle: View {
    let state: AirPodsActivityState

    var body: some View {
        VStack(spacing: 1) {
            Text(state.name)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.white)
            if let model = state.modelName, model != state.name {
                Text(model)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.white.opacity(0.75))
            }
        }
        .lineLimit(1)
        .clearCardShadow()
    }
}

extension View {
    /// Con la tarjeta transparente el texto queda sobre lo que haya detrás: una sombra corta lo despega.
    /// Va en el contenido, nunca en el vidrio (lo aplana)
    func clearCardShadow() -> some View {
        shadow(color: .black.opacity(AppState.shared.airPodsClearCard ? 0.55 : 0), radius: 2.5, y: 0.5)
    }
}

/// El dibujo: los de diadema giran hasta quedar de frente, los de botón salen de su estuche y la bocina late.
struct HeadphonesArt: View {
    let accessory: HeadphoneAccessory
    /// Sólo para dibujar un momento fijo de la animación (pruebas)
    var frozenStage: Stage? = nil

    enum Stage: Int { case hidden, caseShown, arrived }

    @State private var liveStage: Stage = .hidden
    @State private var shine = false
    @State private var wave = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var stage: Stage { frozenStage ?? liveStage }
    private var arrived: Bool { stage == .arrived }

    var body: some View {
        ZStack {
            if accessory.kind != .earbuds {
                ring(delay: 0)
                ring(delay: 0.22)
            } else {
                drawing(accessory.caseSymbol, size: 40)
                    .scaleEffect(stage == .hidden ? 0.6 : (arrived ? 0.8 : 1))
                    .offset(y: arrived ? 16 : 0)
                    .opacity(stage == .caseShown ? 1 : 0)
            }
            device
        }
        .frame(width: 130, height: 66)
        .task { await play() }
    }

    @ViewBuilder
    private var device: some View {
        switch accessory.kind {
        case .overEar:
            drawing(accessory.symbol, size: 50)
                .rotation3DEffect(.degrees(arrived ? 0 : -75), axis: (x: 0.12, y: 1, z: 0), perspective: 0.6)
                .scaleEffect(arrived ? 1 : 0.55)
                .opacity(arrived ? 1 : 0)
        case .earbuds:
            drawing(accessory.symbol, size: 44)
                .scaleEffect(arrived ? 1 : 0.5)
                .offset(y: arrived ? 0 : 12)
                .opacity(arrived ? 1 : 0)
        case .speaker:
            drawing(accessory.symbol, size: 48)
                .scaleEffect(arrived ? 1 : 0.7, anchor: .bottom)
                .opacity(arrived ? 1 : 0)
        }
    }

    /// Blanco con volumen y un brillo que lo cruza una vez, recortado a la figura: sin placa detrás
    private func drawing(_ symbol: String, size: CGFloat) -> some View {
        let image = Image(systemName: symbol).font(.system(size: size, weight: .regular))
        return image
            .foregroundStyle(LinearGradient(colors: [.white, Color(white: 0.74)], startPoint: .top, endPoint: .bottom))
            .overlay {
                LinearGradient(colors: [.clear, .white, .clear], startPoint: .leading, endPoint: .trailing)
                    .frame(width: 26)
                    .rotationEffect(.degrees(18))
                    .offset(x: shine ? 70 : -70)
                    .mask(image)
            }
            .clearCardShadow()
    }

    /// Onda de sonido que se abre al quedar conectados
    private func ring(delay: Double) -> some View {
        Circle()
            .stroke(.white.opacity(0.5), lineWidth: 1.5)
            .frame(width: 58, height: 58)
            .scaleEffect(wave ? 1.9 : 0.8)
            .opacity(wave || !arrived ? 0 : 0.8)
            .animation(.easeOut(duration: 0.95).delay(delay), value: wave)
    }

    private func play() async {
        guard frozenStage == nil, liveStage == .hidden else { return }
        guard !reduceMotion else { liveStage = .arrived; wave = true; return }
        // La isla termina de abrirse
        try? await Task.sleep(for: .seconds(0.25))
        if accessory.kind == .earbuds {
            withAnimation(.spring(response: 0.42, dampingFraction: 0.72)) { liveStage = .caseShown }
            try? await Task.sleep(for: .seconds(0.7))
        }
        guard !Task.isCancelled else { return }
        withAnimation(.spring(response: 0.62, dampingFraction: 0.68)) { liveStage = .arrived }
        try? await Task.sleep(for: .seconds(0.4))
        guard !Task.isCancelled else { return }
        wave = true
        withAnimation(.easeInOut(duration: 0.8)) { shine = true }
    }
}

/// Ala: el ícono entra creciendo y rebota una vez
struct HeadphonesSymbolWing: View {
    let accessory: HeadphoneAccessory
    @State private var hasArrived = false
    @State private var settle = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Image(systemName: accessory.symbol)
            .font(.system(size: 17, weight: .medium))
            .foregroundStyle(.white)
            .scaleEffect(hasArrived ? 1 : 0.6)
            .opacity(hasArrived ? 1 : 0)
            .symbolEffect(.bounce, value: settle)
            .task {
                guard !reduceMotion else { hasArrived = true; return }
                withAnimation(.spring(response: 0.5, dampingFraction: 0.7).delay(0.15)) { hasArrived = true }
                try? await Task.sleep(for: .seconds(0.75))
                settle += 1
            }
    }
}
