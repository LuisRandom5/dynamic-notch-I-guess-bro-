import SwiftUI
import AppKit

// MARK: - ActivityAirPodsPillView (Alas Compactas de Conexión de AirPods en el Notch)
/// Diseño compacto en alas simétricas a los lados del Notch:
/// - Ala izquierda: la animación oficial de tu modelo si aceptaste descargarla; si no, su ícono.
/// - Espacio central: Sensor de cámara del MacBook.
/// - Ala derecha: Círculo de batería en verde (>30%) o rojo (<=29%), limpio sin números ni símbolo de rayo.
public struct ActivityAirPodsPillView: View {
    public let activity: LiveActivity
    @EnvironmentObject var screenService: ScreenService
    @ObservedObject var center = ActivityCenter.shared
    
    @State private var batteryRingProgress: CGFloat = 0.0
    private let wingWidth: CGFloat = 52
    
    // Verde Apple (#30D158)
    private let appleBatteryGreen = Color(red: 0x30 / 255.0, green: 0xD1 / 255.0, blue: 0x58 / 255.0)
    
    public init(activity: LiveActivity) {
        self.activity = activity
    }
    
    private var airpodsState: AirPodsActivityState {
        activity.airpodsState ?? AirPodsActivityState(name: "AirPods", batteryLevel: 100)
    }
    
    private var batteryLevel: Int {
        max(0, min(100, airpodsState.batteryLevel))
    }
    
    @ObservedObject private var appState = AppState.shared
    /// Si acepta la descarga con el aviso en pantalla, la animación entra al terminar
    @ObservedObject private var officialArt = AirPodsOfficialArt.shared

    /// Modelo del aviso (el que pidió el banco de pruebas o los AirPods conectados)
    private var assetIdentity: AirPodsAssetService.Identity? {
        AirPodsAssetService.identity(for: activity.airpodsState)
    }

    /// Los auriculares en el bucle "cargado" (giran a la izquierda del cuadro; el estuche, a la derecha)
    private static let earbudsCrop = CGRect(x: 0.08, y: 0.31, width: 0.38, height: 0.38)

    /// La animación oficial para el ala, según el ajuste "Animación en las alas"
    private var officialWingVideo: AnyView? {
        let isMax = assetIdentity?.product.hasPrefix("AirPodsMax") == true
        switch appState.airPodsAnimationStyle {
        case .earbuds:
            // Los AirPods girando en primer plano, sin estuche (los Max no tienen estuche: ellos solos girando)
            if isMax, let loop = AirPodsAssetService.shared.clipURL(.maxLoop, for: assetIdentity) {
                return AnyView(ProxCardVideoView(url: loop, rate: 1, zoom: 1.1, loops: true).id(loop.path))
            }
            // (Los AirPods de 1.ª generación lo traen como "ProxCard_loop")
            if !isMax, let loop = AirPodsAssetService.shared.clipURL(.charged, for: assetIdentity)
                ?? AirPodsAssetService.shared.clipURL(.maxLoop, for: assetIdentity) {
                return AnyView(ProxCardVideoView(url: loop, rate: 1, loops: true, crop: Self.earbudsCrop).id(loop.path))
            }
        case .minimal, .full:
            break
        }
        guard let clip = officialClipURL else { return nil }
        // Estuche: quieto (se abre y se queda) o girando. Los Max son más anchos: menos acercamiento
        let still = appState.airPodsAnimationStyle != .full
        return AnyView(ProxCardVideoView(url: clip, rate: still ? 1 : 1.4, zoom: isMax ? 1.1 : 1.5,
                                         startAt: still && isMax ? 2.9 : 0,
                                         holdAt: still ? (isMax ? 4.0 : 1.25) : nil)
            .id("\(clip.path)|\(still)"))
    }

    /// Video oficial del modelo conectado (si ya se bajó; si no, empieza a bajarlo para la próxima vez)
    private var officialClipURL: URL? {
        AirPodsAssetService.shared.clipURL(.connectEngage, for: assetIdentity)
    }

    private var batteryColor: Color {
        if batteryLevel >= 30 {
            return appleBatteryGreen
        } else {
            return Color(red: 1.0, green: 0.27, blue: 0.23) // Apple Red (#FF453A)
        }
    }
    
    public var body: some View {
        HStack(spacing: 0) {
            // Ala Izquierda (Leading): Animación de los AirPods girando en bucle ampliada a tamaño óptimo (30x26)
            ZStack {
                if let wing = officialWingVideo {
                    // Un poco más chicos que el alto de la isla, como el ícono del iPhone
                    wing.frame(width: 31, height: 29)
                } else {
                    AirPodsSymbolWing(model: BluetoothAudioService.shared.currentAirPodsModel)
                }
            }
            .frame(width: wingWidth, height: screenService.currentGeometry.height)
            .contentShape(Rectangle())
            
            // Espacio central (coincide con el sensor de la cámara del notch físico)
            Color.clear
                .frame(
                    width: screenService.currentGeometry.width,
                    height: screenService.currentGeometry.height
                )
            
            // Ala Derecha (Trailing): Círculo de batería en verde (>30%) o rojo (<=29%), limpio sin números ni rayo
            ZStack {
                Circle()
                    .stroke(Color.white.opacity(0.18), lineWidth: 2.2)
                    .frame(width: 15, height: 15)
                
                Circle()
                    .trim(from: 0, to: (CGFloat(batteryLevel) / 100.0) * batteryRingProgress)
                    .stroke(
                        batteryColor,
                        style: StrokeStyle(lineWidth: 2.2, lineCap: .round)
                    )
                    .rotationEffect(.degrees(-90))
                    .frame(width: 15, height: 15)
            }
            .frame(width: wingWidth, height: screenService.currentGeometry.height)
            .contentShape(Rectangle())
        }
        .frame(
            width: screenService.currentGeometry.width + (wingWidth * 2),
            height: screenService.currentGeometry.height
        )
        .onAppear {
            withAnimation(.spring(response: 0.65, dampingFraction: 0.78).delay(0.12)) {
                batteryRingProgress = 1.0
            }
        }
    }
}
