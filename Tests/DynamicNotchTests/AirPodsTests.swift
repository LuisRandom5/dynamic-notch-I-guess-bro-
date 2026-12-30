import Foundation
import Testing
@testable import DynamicNotch

@Suite struct AirPodsTests {
    /// Aviso de ejemplo: AirPods 4 (0x2019), izq. 80 %, der. 90 %, estuche 50 % cargando, izquierdo cargando
    private let frame = Data([0x4C, 0x00, 0x07, 0x19, 0x01, 0x19, 0x20, 0x2B, 0x98, 0x55, 0x01, 0x00, 0x00, 0xAA, 0xBB])

    @Test func parsesTheProximityPairingFrame() throws {
        let reading = try #require(AirPodsBLEMonitor.parse(frame, rssi: -50))
        #expect(reading.productIdHex == "0x2019")
        #expect(reading.left == 80)
        #expect(reading.right == 90)
        #expect(reading.caseLevel == 50)
        #expect(reading.caseCharging)
        #expect(reading.leftCharging && !reading.rightCharging)
    }

    @Test func ignoresOtherAppleFrames() {
        // Tipo 0x10 (Nearby Info) y fabricante que no es Apple
        #expect(AirPodsBLEMonitor.parse(Data([0x4C, 0x00, 0x10, 0x05, 0x01, 0x00, 0x00, 0, 0, 0, 0, 0, 0])) == nil)
        #expect(AirPodsBLEMonitor.parse(Data([0x06, 0x00, 0x07, 0x19, 0x01, 0x19, 0x20, 0, 0, 0, 0, 0, 0])) == nil)
    }

    @Test func productTypesByBluetoothCode() {
        #expect(AirPodsAssetService.product(productId: "0x2019", model: .unknownAirPods) == "AirPods1,4")
        #expect(AirPodsAssetService.product(productId: "0x2024", model: .unknownAirPods) == "AirPodsPro1,2")
        #expect(AirPodsAssetService.product(productId: "0x201f", model: .unknownAirPods) == "AirPodsMax1,2")
        // Sin código: por modelo; Beats no tiene animación oficial
        #expect(AirPodsAssetService.product(productId: "", model: .airPodsPro3) == "AirPodsPro1,3")
        #expect(AirPodsAssetService.product(productId: "0x2027", model: .unknownAirPods) == "AirPodsPro1,3")
        #expect(AirPodsAssetService.product(productId: "0x2030", model: .unknownAirPods) == "AirPods3,7")
        #expect(AirPodsAssetService.product(productId: "", model: .beatsFit) == nil)
        #expect(AirPodsModel.detect(from: "", productId: "0x200f") == .airPods2)
    }

    /// El nombre que les puso la persona no dice la generación: manda el código
    @Test func theCodeWinsOverTheName() {
        #expect(AirPodsModel.detect(from: "AirPods Pro de Renata", productId: "0x2027") == .airPodsPro3)
        #expect(AirPodsModel.known(productId: "0x2036") == .airPods5)
        #expect(AirPodsModel.known(productId: "0x2fff") == nil)
        #expect(AirPodsModel.known(productId: "") == nil)
    }

    /// Así llegó una conexión de verdad: el mismo par con tres nombres
    @Test func theSameAirPodsAreAnnouncedOnce() {
        let paired: Set = ["AirPods Pro de Renata"]
        let mine = "AirPods Pro de Renata"
        #expect(!BluetoothAudioService.isAirPodsAlias(mine, paired: paired, announced: nil))
        #expect(BluetoothAudioService.isAirPodsAlias("AirPods Pro", paired: paired, announced: mine))
        #expect(BluetoothAudioService.isAirPodsAlias(mine + " - Find My", paired: paired, announced: nil))
        // Recién emparejados, o cambiar a otros tuyos: sí se avisa
        #expect(!BluetoothAudioService.isAirPodsAlias("AirPods Max", paired: paired, announced: nil))
        #expect(!BluetoothAudioService.isAirPodsAlias("AirPods 4", paired: [mine, "AirPods 4"], announced: mine))
    }

    @Test func lowLevelsDoNotPretendToBeExact() {
        #expect(AirPodsActivityState.airPodsLevelText(10) == "≤10%")
        #expect(AirPodsActivityState.airPodsLevelText(80) == "80%")
        #expect(AirPodsActivityState(name: "", batteryLevel: 80, casePercent: 10).isCaseLow)
        #expect(!AirPodsActivityState(name: "", batteryLevel: 80).isCaseLow)
    }

    @Test func readsPairedAirPodsEvenWhenDisconnected() {
        let report = """
              Connected:
                  Teclado:
                      Product ID: 0x0267
              Not Connected:
                  AirPods Pro - Find My:
                      Product ID: 0x2024
                  AirPods Pro de Renata:
                      Vendor ID: 0x004C
                      Product ID: 0x2027
                  Mouse:
                      Minor Type: Mouse
        """
        let paired = BluetoothReportDevice.parse(report).filter(\.isAirPods)
        #expect(paired.map(\.name) == ["AirPods Pro de Renata"])
        #expect(paired.map(\.productId) == ["0x2027"])
    }
}
