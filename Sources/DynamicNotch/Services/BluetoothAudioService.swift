import CoreAudio
import Foundation
import IOBluetooth

private final class BluetoothDeviceObserver: NSObject {
    static let shared = BluetoothDeviceObserver()
    private var connectNotification: IOBluetoothUserNotification?
    
    func startObserving() {
        connectNotification = IOBluetoothDevice.register(
            forConnectNotifications: self,
            selector: #selector(deviceConnected(notification:device:))
        )
        DNDLogger.log("BluetoothDeviceObserver: IOBluetooth connect notifications registered: \(connectNotification != nil)")
    }
    
    @objc func deviceConnected(notification: IOBluetoothUserNotification, device: IOBluetoothDevice) {
        // Ignorar sondeos y paquetes BLE si el dispositivo no está verdaderamente conectado
        guard device.isConnected() else {
            return
        }
        
        let name = device.name ?? device.nameOrAddress ?? "AirPods"
        DNDLogger.log("BluetoothDeviceObserver: Hardware Bluetooth connected -> '\(name)', isConnected=\(device.isConnected())")
        
        let classKind = HeadphoneAccessory.kind(major: device.deviceClassMajor, minor: device.deviceClassMinor)
        DispatchQueue.main.async {
            // Aquí dentro y no antes: macOS avisa de lo ya conectado mientras el servicio todavía se está creando
            guard BluetoothAudioService.shared.handleAudioConnected(name: name, classKind: classKind) else { return }
            // Sólo los de audio: al apagarse un mouse se olvidaban los AirPods conectados
            device.register(forDisconnectNotification: self, selector: #selector(self.deviceDisconnected(notification:device:)))
        }
    }
    
    @objc func deviceDisconnected(notification: IOBluetoothUserNotification, device: IOBluetoothDevice) {
        let name = device.name ?? device.nameOrAddress ?? "AirPods"
        DNDLogger.log("BluetoothDeviceObserver: Hardware Bluetooth disconnected -> '\(name)'")
        DispatchQueue.main.async {
            BluetoothAudioService.shared.handleAirPodsDisconnected(name: name)
        }
    }
}

public final class BluetoothAudioService: ObservableObject {
    public static let shared = BluetoothAudioService()
    
    @Published public private(set) var currentModel: AirPodsModel = .airPods4
    @Published public private(set) var currentDeviceName: String = "AirPods"
    @Published public private(set) var isAirPodsConnected: Bool = false
    
    public var currentAirPodsModel: AirPodsModel { currentModel }
    /// Código de producto Bluetooth del modelo conectado (p. ej. "0x2019"); vacío si no se conoce
    @Published public private(set) var currentProductId: String = ""

    /// Recién conectados y todavía sin saber qué modelo son (la primera vez que se emparejan)
    public private(set) var isIdentifyingModel = false
    /// Código de producto de cada AirPods emparejado con esta Mac, por nombre: así se sabe el modelo al instante al
    /// conectarlos ("AirPods Pro de Ana" no dice si son Pro, Pro 2 o Pro 3)
    private var pairedProductIds: [String: String] = [:]
    /// Audio Bluetooth de otras marcas que se ha visto, por nombre
    private var accessories: [String: HeadphoneAccessory] = [:]
    /// Lo que dijo macOS de cada aparato emparejado (código de fábrica)
    private var pairedDevices: [String: BluetoothReportDevice] = [:]

    /// Modelo para escribirlo en la tarjeta; nil si no es seguro (mejor nada que otro modelo)
    public var confirmedModelName: String? {
        if let model = AirPodsModel.known(productId: currentProductId) { return L(model.rawValue) }
        switch currentModel {
        case .beatsStudio, .beatsSolo, .beatsFit: return currentModel.rawValue
        default: return nil
        }
    }

    /// Diagnóstico (/debug/airpods-model): hacer como si estuvieran conectados otros AirPods
    public func simulateModel(productId: String) {
        currentProductId = productId
        currentModel = AirPodsModel.detect(from: "", productId: productId)
    }
    public var currentAirPodsSymbol: String { currentModel.symbolName }
    public var currentAirPodsCaseSymbol: String { currentModel.caseSymbolName }
    public var currentAirPodsLeftSymbol: String { currentModel.leftEarbudSymbol }
    public var currentAirPodsRightSymbol: String { currentModel.rightEarbudSymbol }
    
    private var lastConnectedDevice: String = ""
    private var lastAlertTime: Date = Date.distantPast
    private var lastAlertedDeviceName: String = ""
    private let alertCooldown: TimeInterval = 60.0
    /// Al arrancar, macOS reporta como "recién conectados" los AirPods que ya lo estaban (y con otro nombre:
    /// "AirPods 4" por Bluetooth, "AirPods de …" por Core Audio). En esta ventana sólo se registran, sin animación
    private var monitoringStartedAt: Date = .distantFuture
    private let launchGracePeriod: TimeInterval = 6.0
    
    private init() {
        checkConnectedHardware()
        startMonitoringAudioDevices()
        BluetoothDeviceObserver.shared.startObserving()
        loadPairedModels()
    }

    /// Qué AirPods están emparejados, y su animación lista desde antes de conectarlos
    private func loadPairedModels() {
        DispatchQueue.global(qos: .utility).async { [weak self] in
            guard let output = Self.bluetoothReport() else { return }
            let devices = BluetoothReportDevice.parse(output)
            let paired = devices.filter { $0.isAirPods && !$0.productId.isEmpty }
            DispatchQueue.main.async {
                guard let self else { return }
                self.pairedDevices = Dictionary(devices.map { ($0.name, $0) }, uniquingKeysWith: { first, _ in first })
                self.pairedProductIds = Dictionary(paired.map { ($0.name, $0.productId) }, uniquingKeysWith: { first, _ in first })
                let known = paired.filter { AirPodsModel.known(productId: $0.productId) != nil }
                if self.currentProductId.isEmpty,
                   let device = known.first(where: { $0.name == self.currentDeviceName }) ?? (self.isAirPodsConnected ? nil : known.first) {
                    self.currentProductId = device.productId
                    self.currentModel = AirPodsModel.detect(from: device.name, productId: device.productId)
                }
                for device in known {
                    let model = AirPodsModel.detect(from: device.name, productId: device.productId)
                    AirPodsAssetService.shared.prefetch(AirPodsAssetService.identity(productId: device.productId, model: model))
                }
            }
        }
    }

    /// Se conectó algo por Bluetooth: AirPods, otra marca o nada que ver (false)
    @discardableResult
    func handleAudioConnected(name: String, classKind: HeadphoneAccessory.Kind?, isInitialCheck: Bool = false) -> Bool {
        if isAirPods(name) {
            let recent = Date().timeIntervalSince(lastAlertTime) < alertCooldown ? lastAlertedDeviceName : nil
            guard !Self.isAirPodsAlias(name, paired: Set(pairedProductIds.keys), announced: recent) else { return true }
            handleAirPodsConnected(name: name, isInitialCheck: isInitialCheck)
            return true
        }
        let paired = pairedDevices[name]
        guard let accessory = HeadphoneAccessory.detect(name: name, vendorId: paired?.vendorId ?? "",
                                                        productId: paired?.productId ?? "", classKind: classKind)
                ?? accessories[name] else { return false }
        accessories[name] = accessory
        if AppState.shared.announcesOtherHeadphones, shouldAnnounce(name, isInitialCheck: isInitialCheck) {
            DNDLogger.log("BluetoothAudioService: audio de otra marca conectado (\(accessory.subtitle))")
            announce(accessory, name: name)
        }
        return true
    }

    /// Los mismos AirPods llegan con varios nombres en unos segundos ("AirPods Pro de Ana", "AirPods Pro" y
    /// "… - Find My"): sólo cuenta el emparejado. Si no, el aviso salía varias veces y con otro modelo. Pura, con pruebas
    static func isAirPodsAlias(_ name: String, paired: Set<String>, announced: String?) -> Bool {
        if name.hasSuffix("- Find My") { return true }
        guard let announced, announced != name else { return false }
        return !paired.contains(name) && paired.contains(announced)
    }

    /// Por el nombre o, si se lo cambiaron, por su código
    private func isAirPods(_ name: String) -> Bool {
        name.localizedCaseInsensitiveContains("AirPods") || pairedProductIds[name] != nil
    }

    /// Ícono de audífonos de otra marca (para el selector de salida); nil si no se conocen
    public func accessorySymbol(for name: String) -> String? { accessories[name]?.symbol }

    private func announce(_ accessory: HeadphoneAccessory, name: String) {
        AirPodsActivityProvider.shared.publishAirPodsActivity(name: name, batteryLevel: 0, isConnecting: true,
                                                              accessory: accessory, isBatteryKnown: false)
        readBattery(of: name, accessory: accessory, delays: [0.3, 4])
    }

    /// Muchos dicen su batería unos segundos después de conectarse: se pregunta dos veces y, si no la dan, no se pone
    private func readBattery(of name: String, accessory: HeadphoneAccessory, delays: [TimeInterval]) {
        guard let delay = delays.first else { return }
        DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + delay) { [weak self] in
            let device = Self.bluetoothReport().map(BluetoothReportDevice.parse)?.first { $0.isConnected && $0.name == name }
            DispatchQueue.main.async {
                guard let self else { return }
                var accessory = accessory
                if let device {
                    self.pairedDevices[name] = device
                    // La primera vez que se emparejan, aquí se sabe el modelo exacto
                    accessory = HeadphoneAccessory.detect(name: name, vendorId: device.vendorId, productId: device.productId,
                                                          classKind: accessory.kind) ?? accessory
                    self.accessories[name] = accessory
                }
                // Si ya la cerró o se conectó otra cosa, no se vuelve a mostrar
                guard ActivityCenter.shared.activeActivities.contains(where: { $0.airpodsState?.name == name }) else { return }
                if let level = device?.primary {
                    AirPodsActivityProvider.shared.publishAirPodsActivity(
                        name: name, batteryLevel: level, leftPercent: device?.left, rightPercent: device?.right,
                        casePercent: device?.caseLevel, isConnecting: true, accessory: accessory)
                } else {
                    self.readBattery(of: name, accessory: accessory, delays: Array(delays.dropFirst()))
                }
            }
        }
    }
    
    private func checkConnectedHardware() {
        if let paired = IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice] {
            for dev in paired where dev.isConnected() {
                let devName = dev.name ?? dev.nameOrAddress ?? ""
                if devName.localizedCaseInsensitiveContains("AirPods") {
                    let detected = AirPodsModel.detect(from: devName)
                    self.currentModel = detected
                    self.currentDeviceName = devName
                    self.isAirPodsConnected = true
                    self.lastConnectedDevice = devName
                    self.lastAlertedDeviceName = devName
                    DNDLogger.log("BluetoothAudioService: Hardware inicial detectado: '\(devName)' -> \(detected.rawValue) (symbol: \(detected.symbolName))")
                    break
                }
            }
        }
    }
    
    public func symbolForDeviceName(_ name: String) -> String {
        if isAirPodsConnected && (lastConnectedDevice == name || name.localizedCaseInsensitiveContains("AirPods")) {
            return currentModel.symbolName
        }
        return AirPodsModel.detect(from: name).symbolName
    }
    
    public func handleAirPodsConnected(name: String, isInitialCheck: Bool = false) {
        // El código de estos, no el de los que estaban antes
        let productId = pairedProductIds[name] ?? ""
        let detected = AirPodsModel.detect(from: name, productId: productId)
        self.currentModel = detected
        self.currentProductId = productId
        self.currentDeviceName = name
        self.isAirPodsConnected = true
        
        guard shouldAnnounce(name, isInitialCheck: isInitialCheck) else { return }
        DNDLogger.log("BluetoothAudioService.handleAirPodsConnected: Disparando alerta de conexión para '\(name)' (\(detected.rawValue))")
        fetchBatteryAndTriggerAlert(deviceName: name)
    }

    /// Una vez por conexión: no al arrancar, ni dos veces por el mismo aparato en un minuto
    private func shouldAnnounce(_ name: String, isInitialCheck: Bool) -> Bool {
        guard AppState.shared.enableAirPodsAnimation else { return false }
        // Si es el escaneo de arranque o ya está conectado como salida actual, solo registrar sin alertar
        if isInitialCheck || Date().timeIntervalSince(monitoringStartedAt) < launchGracePeriod {
            lastConnectedDevice = name
            lastAlertedDeviceName = name
            return false
        }
        if name == lastConnectedDevice { return false }
        let now = Date()
        let isRepeated = now.timeIntervalSince(lastAlertTime) < alertCooldown && name == lastAlertedDeviceName
        lastConnectedDevice = name
        guard !isRepeated else { return false }
        lastAlertedDeviceName = name
        lastAlertTime = now
        return true
    }
    
    public func handleAirPodsDisconnected(name: String) {
        DNDLogger.log("BluetoothAudioService.handleAirPodsDisconnected: '\(name)'")
        // La copia de Buscar va y viene por su cuenta
        if name.hasSuffix("- Find My") { return }
        if accessories[name] != nil {
            if lastConnectedDevice == name { lastConnectedDevice = "" }
            return
        }
        if lastConnectedDevice == name || lastConnectedDevice.localizedCaseInsensitiveContains("AirPods") {
            self.lastConnectedDevice = ""
            self.isAirPodsConnected = false
            self.currentDeviceName = ""
        }
    }
    
    public func startMonitoringAudioDevices() {
        monitoringStartedAt = Date()
        var defaultDevAddress = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        
        var devListAddress = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        
        let listener: AudioObjectPropertyListenerProc = { _, _, _, _ in
            DispatchQueue.main.async {
                BluetoothAudioService.shared.checkDefaultOutputDevice()
            }
            return noErr
        }
        
        AudioObjectAddPropertyListener(
            AudioObjectID(kAudioObjectSystemObject),
            &defaultDevAddress,
            listener,
            nil
        )
        AudioObjectAddPropertyListener(
            AudioObjectID(kAudioObjectSystemObject),
            &devListAddress,
            listener,
            nil
        )
        
        // Verificación de dispositivos Bluetooth ya emparejados y conectados
        if let paired = IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice] {
            for dev in paired {
                if dev.isConnected() {
                    let devName = dev.name ?? dev.nameOrAddress ?? ""
                    if devName.localizedCaseInsensitiveContains("AirPods") {
                        DNDLogger.log("BluetoothAudioService: Paired AirPods already connected on launch: '\(devName)'")
                        self.lastConnectedDevice = devName
                        self.lastAlertedDeviceName = devName
                        dev.register(forDisconnectNotification: BluetoothDeviceObserver.shared, selector: #selector(BluetoothDeviceObserver.deviceDisconnected(notification:device:)))
                    }
                }
            }
        }
        
        // Verificación inicial silenciosa de estado actual al arrancar
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
            BluetoothAudioService.shared.checkDefaultOutputDevice(isInitialCheck: true)
        }
    }
    
    public func checkDefaultOutputDevice(isInitialCheck: Bool = false) {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        
        var deviceID: AudioDeviceID = 0
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        let status = AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject),
            &address,
            0,
            nil,
            &size,
            &deviceID
        )
        
        guard status == noErr else {
            DNDLogger.log("BluetoothAudioService.checkDefaultOutputDevice: Failed to query default output device")
            return
        }
        
        var nameAddress = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyDeviceNameCFString,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        
        var cfName: CFString?
        var nameSize = UInt32(MemoryLayout<CFString?>.size)
        let nameStatus = withUnsafeMutablePointer(to: &cfName) { ptr in
            AudioObjectGetPropertyData(
                deviceID,
                &nameAddress,
                0,
                nil,
                &nameSize,
                ptr
            )
        }
        
        guard nameStatus == noErr, let name = cfName as String? else {
            DNDLogger.log("BluetoothAudioService.checkDefaultOutputDevice: Failed to get device name for id \(deviceID)")
            return
        }
        
        DNDLogger.log("BluetoothAudioService.checkDefaultOutputDevice: Active output device is '\(name)', last reported: '\(lastConnectedDevice)'")
        
        // 1. AirPods, o cualquier audio Bluetooth (algunos no avisan por IOBluetooth y sólo aparecen aquí)
        if isAirPods(name) {
            if isInitialCheck {
                self.lastConnectedDevice = name
                self.lastAlertedDeviceName = name
            } else if name != self.lastConnectedDevice {
                handleAirPodsConnected(name: name, isInitialCheck: false)
            }
            return
        }
        // Un coche o una tele no dicen qué son: sin tipo conocido no hay aviso
        if Self.isBluetooth(deviceID), handleAudioConnected(name: name, classKind: nil, isInitialCheck: isInitialCheck) { return }
        
        // 2. Si la salida activa NO son AirPods (ej. altavoces del Mac), resetear
        if !self.lastConnectedDevice.isEmpty {
            DNDLogger.log("BluetoothAudioService: Salida activa es '\(name)'. Reseteando lastConnectedDevice desde '\(self.lastConnectedDevice)'.")
            self.lastConnectedDevice = ""
        }
    }
    
    private static func isBluetooth(_ deviceID: AudioDeviceID) -> Bool {
        var address = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyTransportType,
                                                 mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var transport: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, &transport) == noErr else { return false }
        return transport == kAudioDeviceTransportTypeBluetooth || transport == kAudioDeviceTransportTypeBluetoothLE
    }

    public struct ConnectedAirPodsDetails {
        public let deviceName: String
        public let modelName: String
        public let primaryBattery: Int?
        public let leftBattery: Int?
        public let rightBattery: Int?
        public let caseBattery: Int?
    }
    
    private static func bluetoothReport() -> String? {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/sbin/system_profiler")
        task.arguments = ["SPBluetoothDataType"]
        
        let pipe = Pipe()
        task.standardOutput = pipe
        
        guard (try? task.run()) != nil else { return nil }
        task.waitUntilExit()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        return String(data: data, encoding: .utf8)
    }

    public func queryConnectedAirPods(named name: String? = nil) -> ConnectedAirPodsDetails? {
        Self.bluetoothReport().flatMap { parseAirPodsDetails(from: $0, named: name) }
    }
    
    private func parseAirPodsDetails(from text: String, named name: String?) -> ConnectedAirPodsDetails? {
        let connected = BluetoothReportDevice.parse(text).filter { $0.isConnected && $0.isAirPods }
        guard let device = connected.first(where: { $0.name == name }) ?? connected.first else { return nil }
        let currentDevice = device.name
        let productId = device.productId
        let detectedModel = AirPodsModel.detect(from: currentDevice, productId: productId)
        let model = detectedModel.rawValue
        
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            self.currentModel = detectedModel
            if !productId.isEmpty {
                self.currentProductId = productId
                self.pairedProductIds[currentDevice] = productId
            }
            self.isIdentifyingModel = false
            self.currentDeviceName = currentDevice
            self.isAirPodsConnected = true
            DNDLogger.log("BluetoothAudioService: Modelo confirmado por ProductID (\(productId)) -> \(detectedModel.rawValue) (\(detectedModel.symbolName))")
            // Animaciones oficiales del modelo, listas para la próxima vez que se conecten
            AirPodsAssetService.shared.prefetch(AirPodsAssetService.identity(productId: productId, model: detectedModel))
        }
        
        return ConnectedAirPodsDetails(
            deviceName: currentDevice,
            modelName: model,
            primaryBattery: device.primary,
            leftBattery: device.left,
            rightBattery: device.right,
            caseBattery: device.caseLevel
        )
    }
    
    private func fetchBatteryAndTriggerAlert(deviceName: String) {
        DNDLogger.log("BluetoothAudioService.fetchBatteryAndTriggerAlert for: \(deviceName)")
        
        isIdentifyingModel = currentProductId.isEmpty && deviceName.localizedCaseInsensitiveContains("AirPods")
        // 1. Mostrar de inmediato la animación de las alas del Notch para 0 ms de retardo
        DispatchQueue.main.async {
            AirPodsActivityProvider.shared.publishAirPodsActivity(
                name: deviceName,
                batteryLevel: 0,
                duration: 13.0,
                isConnecting: true,
                isBatteryKnown: false
            )
        }
        
        // 2. Consultar system_profiler en segundo plano para obtener porcentajes reales
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self = self else { return }
            let details = self.queryConnectedAirPods(named: deviceName)
            
            let displayName = details?.deviceName ?? deviceName
            let primaryBattery = details?.primaryBattery
            let leftBat = details?.leftBattery
            let rightBat = details?.rightBattery
            let caseBat = details?.caseBattery
            
            DNDLogger.log("BluetoothAudioService.fetchBatteryAndTriggerAlert details queried: \(displayName), bat=\(primaryBattery ?? -1)%, L=\(leftBat ?? -1), R=\(rightBat ?? -1), C=\(caseBat ?? -1)")
            
            DispatchQueue.main.async {
                self.isIdentifyingModel = false
                AirPodsActivityProvider.shared.publishAirPodsActivity(
                    name: displayName,
                    batteryLevel: primaryBattery ?? 0,
                    leftPercent: leftBat,
                    rightPercent: rightBat,
                    casePercent: caseBat,
                    duration: 13.0,
                    isConnecting: true,
                    isBatteryKnown: primaryBattery != nil
                )
            }
        }
    }
}
