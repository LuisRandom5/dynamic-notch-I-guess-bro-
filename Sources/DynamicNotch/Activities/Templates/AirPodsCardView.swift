import AppKit
import SwiftUI

/// Tarjeta de los AirPods al tocar la isla, como la del iPhone: auricular izquierdo, estuche y auricular derecho
/// con las imágenes oficiales de Apple (si ya se bajaron) y la batería de cada uno.
struct AirPodsCardView: View {
    let state: AirPodsActivityState
    @ObservedObject private var ble = AirPodsBLEMonitor.shared

    /// Ya terminó el estuche abriéndose
    @State private var introEnded = false
    /// Las partes ya entraron (una tras otra)
    @State private var partsShown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Dura el estuche abriéndose (se detiene abierto de frente, antes de girar); después entra la batería de cada parte
    private static let introDuration = 2.4

    /// Video del estuche abriéndose, sólo recién conectados
    private var introURL: URL? {
        guard state.isConnecting, !introEnded, !reduceMotion else { return nil }
        return AirPodsAssetService.shared.clipURL(.connectEngage, for: identity)
    }

    private var identity: AirPodsAssetService.Identity? { AirPodsAssetService.identity(for: state) }

    /// Lectura Bluetooth reciente del mismo modelo (trae si algo está cargando)
    private var reading: AirPodsBLEMonitor.Reading? {
        guard let r = ble.latest, Date().timeIntervalSince(r.at) < 60,
              identity.map({ AirPodsAssetService.product(productId: r.productIdHex, model: .unknownAirPods) == $0.product }) ?? false else { return nil }
        return r
    }

    var body: some View {
        IslandExpandedTemplate {
            EmptyView()
        } trailing: {
            EmptyView()
        } center: {
            HeadphonesCardTitle(state: state)
        } bottom: {
            HStack(alignment: .bottom, spacing: 18) {
                if let identity, identity.product.hasPrefix("AirPodsMax") {
                    VStack(spacing: 6) {
                        if let loop = AirPodsAssetService.shared.clipURL(.maxLoop, for: identity) {
                            ProxCardVideoView(url: loop, rate: 1, zoom: 1.7, loops: true)
                                .frame(width: 96, height: 70)
                        } else {
                            Image(systemName: "airpodsmax")
                                .font(.system(size: 30))
                                .foregroundStyle(.white.opacity(0.9))
                                .frame(width: 96, height: 70)
                        }
                        Text(state.isBatteryKnown ? state.levelText(state.batteryLevel) : "—")
                            .font(.system(size: 12, weight: .semibold, design: .rounded).monospacedDigit())
                            .foregroundStyle(state.isBatteryKnown && state.batteryLevel <= 20 ? DesignTokens.red : .white.opacity(0.85))
                    }
                } else {
                    part(images: ["ProxCard_L"], symbol: BluetoothAudioService.shared.currentAirPodsLeftSymbol,
                         level: reading?.left ?? state.leftPercent, charging: reading?.leftCharging ?? false)
                        .modifier(PartEntrance(shown: partsShown, order: 0, x: 14))
                    part(images: [(reading?.caseCharging ?? false) ? "ProxCard_case-closed-charging" : "ProxCard_case-closed-charged",
                                  "ProxCard_case-closed"],
                         symbol: BluetoothAudioService.shared.currentAirPodsCaseSymbol,
                         level: reading?.caseLevel ?? state.casePercent, charging: reading?.caseCharging ?? false)
                        .modifier(PartEntrance(shown: partsShown, order: 1, x: 0))
                    part(images: ["ProxCard_R"], symbol: BluetoothAudioService.shared.currentAirPodsLeftSymbol,
                         level: reading?.right ?? state.rightPercent, charging: reading?.rightCharging ?? false, mirrored: true)
                        .modifier(PartEntrance(shown: partsShown, order: 2, x: -14))
                }
            }
            .frame(maxWidth: .infinity)
            .opacity(introURL == nil ? 1 : 0)
            .overlay {
                if let introURL {
                    ProxCardVideoView(url: introURL, rate: 1, zoom: 1.35, holdAt: 1.85)
                        .frame(width: 124, height: 64)
                        .id(introURL.path)
                        .transition(.opacity)
                        .task {
                            try? await Task.sleep(for: .seconds(Self.introDuration))
                            guard !Task.isCancelled else { return }
                            withAnimation(.easeInOut(duration: 0.35)) { introEnded = true }
                            partsShown = true
                        }
                }
            }
            .padding(.bottom, 4)
        }
        .onAppear {
            AirPodsBLEMonitor.shared.scan(for: 6)
            if introURL == nil { partsShown = true }
        }
        // Si el video se va por otra razón, las partes no se quedan escondidas
        .onChange(of: introURL == nil) { _, ended in if ended { partsShown = true } }
    }

    @ViewBuilder
    private func part(images: [String], symbol: String, level: Int?, charging: Bool, mirrored: Bool = false) -> some View {
        VStack(spacing: 6) {
            Group {
                // El primer nombre que exista (los AirPods de 1.ª generación nombran distinto su estuche)
                if let url = images.lazy.compactMap({ AirPodsAssetService.shared.imageURL($0, for: identity) }).first,
                   let nsImage = NSImage(contentsOf: url) {
                    Image(nsImage: nsImage)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                } else {
                    Image(systemName: symbol)
                        .font(.system(size: 23, weight: .regular))
                        .foregroundStyle(.white.opacity(0.9))
                        .scaleEffect(x: mirrored ? -1 : 1)
                }
            }
            .frame(width: 44, height: 38)

            HStack(spacing: 3) {
                if charging {
                    Image(systemName: "bolt.fill")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(DesignTokens.green)
                }
                Text(level.map(AirPodsActivityState.airPodsLevelText) ?? "—")
                    .font(.system(size: 12, weight: .semibold, design: .rounded).monospacedDigit())
                    .foregroundStyle(level.map { $0 <= 20 } ?? false ? DesignTokens.red : .white.opacity(0.85))
            }
        }
    }
}

/// Cada parte sale del centro (de donde estaba el estuche) y se acomoda en su lugar
private struct PartEntrance: ViewModifier {
    let shown: Bool
    let order: Int
    let x: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let visible = shown || reduceMotion
        content
            .scaleEffect(visible ? 1 : 0.7)
            .offset(x: visible ? 0 : x)
            .opacity(visible ? 1 : 0)
            .animation(reduceMotion ? nil : .spring(response: 0.48, dampingFraction: 0.7).delay(Double(order) * 0.08), value: shown)
    }
}
