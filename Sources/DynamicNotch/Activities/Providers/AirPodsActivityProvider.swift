import SwiftUI

public final class AirPodsActivityProvider: ObservableObject {
    public static let shared = AirPodsActivityProvider()
    public let providerId: String = "airpods"
    
    /// Ancho de la tarjeta abierta
    static let cardWidth: CGFloat = 320
    /// Lo que baja la isla al pasar el puntero
    static let peekHeight: CGFloat = 40

    private init() {}
    
    public func publishAirPodsActivity(
        name: String,
        batteryLevel: Int,
        leftPercent: Int? = nil,
        rightPercent: Int? = nil,
        casePercent: Int? = nil,
        duration: TimeInterval = 13.0,
        assetProduct: String? = nil,
        assetVariant: String? = nil,
        isConnecting: Bool = false,
        accessory: HeadphoneAccessory? = nil,
        isBatteryKnown: Bool = true
    ) {
        guard AppState.shared.enableAirPodsAnimation else { return }
        // Para la próxima vez: las animaciones oficiales de este modelo (se bajan una vez de Apple, si lo aceptó)
        if assetProduct == nil, accessory == nil { AirPodsAssetService.shared.prefetch(AirPodsAssetService.currentIdentity) }
        
        var state = AirPodsActivityState(
            name: name,
            batteryLevel: batteryLevel,
            leftPercent: leftPercent,
            rightPercent: rightPercent,
            casePercent: casePercent,
            assetProduct: assetProduct,
            assetVariant: assetVariant
        )
        
        if let accessory {
            state.accessory = accessory
            state.modelName = accessory.subtitle
        } else if assetProduct == nil {
            state.modelName = BluetoothAudioService.shared.confirmedModelName
        }
        state.isBatteryKnown = isBatteryKnown
        state.isConnecting = isConnecting

        let asks = assetProduct == nil && accessory == nil && AirPodsOfficialArt.shared.shouldAsk(for: AirPodsAssetService.currentIdentity)
        var activity = LiveActivity(
            id: providerId,
            priority: ActivityRelevance.hardwareEvent, // supera llamadas y volumen
            style: .airpodsPill,
            // Al tocar la isla: la tarjeta con cada auricular y el estuche, como el iPhone
            expandedView: AnyView(AirPodsExpandedView(state: state)),
            tint: DesignTokens.green,
            duration: asks ? max(duration, 30) : duration,
            airpodsState: state,
            isUrgent: true
        )
        activity.title = name
        // Compacta; la pregunta de la descarga necesita el ancho normal para su texto
        if !asks { activity.customExpandedWidth = Self.cardWidth }
        // Alguien nuevo: la isla se abre un momento con la pregunta. Si no contesta, se cierra sola
        if asks {
            activity.alert = ActivityAlertConfiguration(duration: 20, evenIfHovered: true)
        } else if isConnecting, AppState.shared.airPodsOpenCardOnConnect,
                  !ActivityCenter.shared.activeActivities.contains(where: { $0.id == providerId }) {
            // Como la tarjeta del iPhone: el estuche se abre y luego la batería de cada parte
            activity.alert = ActivityAlertConfiguration(duration: 8, evenIfHovered: true)
        }
        // Escucha unos segundos el aviso Bluetooth: dice si algo está cargando (y, con suerte, el color)
        if accessory == nil { AirPodsBLEMonitor.shared.scan(for: 6) }
        
        DispatchQueue.main.async {
            ActivityCenter.shared.show(activity)
        }
    }
}
