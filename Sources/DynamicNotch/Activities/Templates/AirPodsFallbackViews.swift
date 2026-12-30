import SwiftUI

// Lo que se ve sin las animaciones oficiales: el ícono del modelo (SF Symbols, que Apple da para nombrar sus productos en
// apps) y la pregunta para descargarlas.

/// Ala: cada auricular entra por su lado y los dos se asientan juntos
struct AirPodsSymbolWing: View {
    let model: AirPodsModel
    @State private var hasArrived = false
    @State private var settle = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var isPair: Bool { model.leftEarbudSymbol != model.rightEarbudSymbol }

    var body: some View {
        Group {
            if isPair {
                HStack(spacing: 2) {
                    earbud(model.leftEarbudSymbol, from: -7)
                    earbud(model.rightEarbudSymbol, from: 7)
                }
            } else {
                Image(systemName: model.symbolName)
                    .font(.system(size: 17, weight: .medium))
                    .scaleEffect(hasArrived ? 1 : 0.6)
                    .opacity(hasArrived ? 1 : 0)
                    .symbolEffect(.bounce, value: settle)
            }
        }
        .foregroundStyle(.white)
        .onAppear {
            guard !reduceMotion else { hasArrived = true; return }
            withAnimation(.spring(response: 0.5, dampingFraction: 0.72).delay(0.15)) { hasArrived = true }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.75) { settle += 1 }
        }
    }

    private func earbud(_ symbol: String, from offset: CGFloat) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 17, weight: .medium))
            .offset(x: hasArrived ? 0 : offset)
            .opacity(hasArrived ? 1 : 0)
            .symbolEffect(.bounce, value: settle)
    }
}

/// Tarjeta de los AirPods. La primera vez pregunta por las animaciones; después, la batería de cada parte
struct AirPodsExpandedView: View {
    let state: AirPodsActivityState
    @ObservedObject private var art = AirPodsOfficialArt.shared
    /// La descarga se pidió desde esta tarjeta: se queda aquí hasta que termine
    @State private var startedHere = false

    var body: some View {
        let identity = AirPodsAssetService.identity(for: state)
        if let accessory = state.accessory {
            HeadphonesCardView(state: state, accessory: accessory)
        } else if let identity, art.choice == .unasked || (startedHere && art.download != .idle) {
            AirPodsArtQuestion(name: state.name, symbol: BluetoothAudioService.shared.currentAirPodsSymbol, download: art.download) {
                startedHere = true
                art.allow(for: identity)
            } onDecline: {
                art.decline()
                ActivityCenter.shared.collapseExpandedActivity()
            }
        } else {
            AirPodsCardView(state: state).id(art.revision)
        }
    }
}

struct AirPodsArtQuestion: View {
    let name: String
    let symbol: String
    let download: AirPodsOfficialArt.Download
    let onAllow: () -> Void
    let onDecline: () -> Void

    var body: some View {
        IslandExpandedTemplate {
            EmptyView()
        } trailing: {
            EmptyView()
        } center: {
            HStack(spacing: 12) {
                Image(systemName: symbol)
                    .font(.system(size: 24, weight: .regular))
                    .foregroundStyle(.white)
                    .frame(width: 34)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white)
                    Text(detail)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(.white.opacity(0.62))
                }
                .lineLimit(1)
                Spacer(minLength: 0)
            }
        } bottom: {
            HStack(spacing: 8) {
                if download == .running {
                    ProgressView().controlSize(.small).frame(maxWidth: .infinity).frame(height: 32)
                } else {
                    button(L("Ahora no"), filled: false, action: onDecline)
                    button(download == .failed ? L("Reintentar") : L("Descargar"), filled: true, action: onAllow)
                }
            }
        }
    }

    private var title: String {
        switch download {
        case .idle: return L("¿Ver la animación oficial de tus AirPods?")
        case .running: return L("Descargando de Apple…")
        case .failed: return L("No se pudo descargar")
        }
    }

    private var detail: String {
        switch download {
        case .idle: return L("Se descarga de Apple una sola vez (unos 10 MB)")
        case .running: return name
        case .failed: return L("Revisa tu conexión a internet")
        }
    }

    private func button(_ title: String, filled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(filled ? .black : .white)
                .frame(maxWidth: .infinity)
                .frame(height: 32)
                .background(Capsule().fill(Color.white.opacity(filled ? 0.95 : 0.14)))
                .contentShape(Capsule())
        }
        .buttonStyle(BouncyButtonStyle(scaleAmount: 0.96))
    }
}
