import Foundation
import Testing
@testable import DynamicNotch

@Suite struct HeadphoneAccessoryTests {
    @Test(arguments: [
        ("WH-1000XM5", "Sony", HeadphoneAccessory.Kind.overEar), ("WF-C700N", "Sony", .earbuds),
        ("JBL Flip 6", "JBL", .speaker), ("JBL Wave Buds", "JBL", .earbuds),
        ("Galaxy Buds3 Pro", "Samsung", .earbuds), ("Bose QuietComfort Ultra", "Bose", .overEar),
        ("Soundcore Liberty Buds", "Soundcore", .earbuds), ("Nothing Ear (2)", "Nothing", .earbuds),
        ("Beats de Renata", "Beats", .overEar),
    ])
    func readsBrandAndKindFromTheName(name: String, brand: String, kind: HeadphoneAccessory.Kind) {
        let found = HeadphoneAccessory.detect(name: name)
        #expect(found?.brand == brand)
        #expect(found?.kind == kind)
    }

    @Test func theFactoryCodeNamesTheBeats() {
        let pill = HeadphoneAccessory.detect(name: "Bocina de Renata", vendorId: "0x004C", productId: "0x201A")
        #expect(pill?.subtitle == "Beats Pill")
        #expect(pill?.kind == .speaker)
        // Antes ese código contaba como AirPods 4
        #expect(AirPodsModel.known(productId: "0x201a") == nil)
        // El mismo número de otro fabricante no es Beats
        #expect(HeadphoneAccessory.detect(name: "Cosa", vendorId: "0x1234", productId: "0x201A") == nil)
    }

    @Test func renamedOrUnknownStillWorkByClass() {
        #expect(HeadphoneAccessory.detect(name: "Mis cascos", vendorId: "0x054C", classKind: .overEar)?.brand == "Sony")
        let unknown = HeadphoneAccessory.detect(name: "XYZ-20", classKind: .overEar)
        #expect(unknown?.brand == nil)
        #expect(unknown?.kind == .overEar)
    }

    @Test func otherDevicesAreNotHeadphones() {
        for name in ["UGREEN BLE Mouse", "Logitech MX Keys", "iPhone de Renata", "Mi coche", "Google Go"] {
            #expect(HeadphoneAccessory.detect(name: name) == nil, "\(name)")
        }
        #expect(HeadphoneAccessory.kind(major: 5, minor: 1) == nil)   // teclado o mouse
        #expect(HeadphoneAccessory.kind(major: 4, minor: 8) == nil)   // coche
        #expect(HeadphoneAccessory.kind(major: 4, minor: 6) == .overEar)
    }

    @Test func readsTheBluetoothReport() throws {
        let report = """
              Connected:
                  WH-1000XM5:
                      Vendor ID: 0x054C
                      Battery Level: 70%
              Not Connected:
                  Audífonos de Renata:
                      Vendor ID: 0x004C
                      Product ID: 0x2027
                      Left Battery Level: 80%
                      Right Battery Level: 60%
        """
        let devices = BluetoothReportDevice.parse(report)
        #expect(devices.map(\.isConnected) == [true, false])
        #expect(devices.first?.primary == 70)
        let renamed = try #require(devices.last)
        #expect(renamed.isAirPods)
        #expect(renamed.primary == 80)
        #expect(renamed.caseLevel == nil)
        // Nada conectado: los apagados no cuentan como conectados
        #expect(BluetoothReportDevice.parse(report.components(separatedBy: "\n").dropFirst(4).joined(separator: "\n")).allSatisfy { !$0.isConnected })
    }
}
