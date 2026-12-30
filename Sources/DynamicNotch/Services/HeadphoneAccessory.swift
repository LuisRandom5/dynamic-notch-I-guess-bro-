import AppKit
import Foundation

/// Audífonos y bocinas Bluetooth que no son AirPods: marca, tipo e ícono. La marca sale del código de fábrica o del
/// nombre; si no es segura no se escribe. Los dibujos son SF Symbols: nada de fotos de otras marcas.
public struct HeadphoneAccessory: Equatable {
    public enum Kind: Equatable { case overEar, earbuds, speaker }

    public var kind: Kind
    public var brand: String?
    /// Modelo exacto por código ("Beats Studio Pro"); los demás traen el modelo en su nombre
    public var model: String?
    private var beatsSymbol: String?

    init(kind: Kind, brand: String? = nil, model: String? = nil, beatsSymbol: String? = nil) {
        self.kind = kind
        self.brand = brand
        self.model = model
        self.beatsSymbol = beatsSymbol
    }

    // MARK: Íconos

    /// Un símbolo que este macOS no tenga dejaría el hueco vacío: se usa el genérico
    private static func available(_ symbol: String?, or fallback: String) -> String {
        guard let symbol, NSImage(systemSymbolName: symbol, accessibilityDescription: nil) != nil else { return fallback }
        return symbol
    }

    public var symbol: String {
        switch kind {
        case .overEar: return Self.available(beatsSymbol, or: "headphones")
        case .earbuds: return Self.available(beatsSymbol, or: "earbuds")
        case .speaker: return Self.available(beatsSymbol, or: "hifispeaker.fill")
        }
    }

    public var caseSymbol: String { Self.available(beatsSymbol.map { $0 + ".chargingcase" }, or: "earbuds.case") }

    /// Lo que va bajo el nombre: "Beats Studio Pro", "Sony · Audífonos" o "Audífonos Bluetooth"
    public var subtitle: String {
        if let model { return model }
        let type = kind == .speaker ? L("Bocina") : L("Audífonos")
        if let brand { return "\(brand) · \(type)" }
        return "\(type) Bluetooth"
    }

    // MARK: Detección (pura, con pruebas)

    /// Clase Bluetooth del aparato: 0x04 es audio; el tipo menor dice qué. Coches, micrófonos y pantallas no cuentan
    static func kind(major: UInt32, minor: UInt32) -> Kind? {
        guard major == 0x04 else { return nil }
        switch minor {
        case 0x01, 0x06: return .overEar
        case 0x05, 0x07, 0x0A: return .speaker
        default: return nil
        }
    }

    /// `classKind`: lo que dijo su clase Bluetooth. nil si no hay nada que indique que son audífonos
    static func detect(name: String, vendorId: String = "", productId: String = "", classKind: Kind? = nil) -> HeadphoneAccessory? {
        if isApple(vendorId), let beats = beats(productId: productId) { return beats }
        let lower = name.lowercased()
        let brand = brands.first { entry in entry.tokens.contains { matches(lower, $0) } }?.name ?? brand(vendorId: vendorId)
        guard let kind = kind(name: lower, brand: brand) ?? classKind ?? (brand == "Beats" ? .overEar : nil) else { return nil }
        return HeadphoneAccessory(kind: kind, brand: brand, beatsSymbol: brand == "Beats" && kind == .overEar ? "beats.headphones" : nil)
    }

    static func isApple(_ vendorId: String) -> Bool { vendorId.lowercased().hasPrefix("0x004c") }

    /// Los de 0x2016 en adelante los declara macOS en CoreTypes; los anteriores son los códigos conocidos de cada modelo
    private static func beats(productId: String) -> HeadphoneAccessory? {
        func make(_ model: String, _ kind: Kind, _ symbol: String?) -> HeadphoneAccessory {
            HeadphoneAccessory(kind: kind, brand: "Beats", model: model, beatsSymbol: symbol)
        }
        switch productId.lowercased() {
        case "0x2003": return make("Powerbeats3", .earbuds, "beats.powerbeats3")
        case "0x2005": return make("BeatsX", .earbuds, "beats.earphones")
        case "0x2006": return make("Beats Solo3", .overEar, "beats.headphones")
        case "0x2009": return make("Beats Studio3", .overEar, "beats.headphones")
        case "0x200b": return make("Powerbeats Pro", .earbuds, "beats.powerbeats.pro")
        case "0x200c": return make("Beats Solo Pro", .overEar, "beats.headphones")
        case "0x200d": return make("Powerbeats", .earbuds, "beats.powerbeats")
        case "0x2010": return make("Beats Flex", .earbuds, "beats.earphones")
        case "0x2011": return make("Beats Studio Buds", .earbuds, "beats.studiobuds")
        case "0x2012": return make("Beats Fit Pro", .earbuds, "beats.fitpro")
        case "0x2016": return make("Beats Studio Buds +", .earbuds, "beats.studiobuds.plus")
        case "0x2017": return make("Beats Studio Pro", .overEar, "beats.headphones")
        case "0x201a": return make("Beats Pill", .speaker, "beats.pill")
        case "0x201d": return make("Powerbeats Pro 2", .earbuds, "beats.powerbeats.pro")
        case "0x2025": return make("Beats Solo 4", .overEar, "beats.headphones")
        case "0x2026": return make("Beats Solo Buds", .earbuds, "beats.solobuds")
        case "0x202f": return make("Powerbeats Fit", .earbuds, "beats.fitpro")
        default: return nil
        }
    }

    private static let brands: [(name: String, tokens: [String])] = [
        ("Beats", ["beats", "powerbeats", "beatsx"]),
        ("Sony", ["sony", "wh-", "wf-", "wi-", "linkbuds", "ult wear"]),
        ("JBL", ["jbl"]),
        ("Bose", ["bose", "quietcomfort", "soundlink"]),
        ("Samsung", ["samsung", "galaxy buds"]),
        ("Google", ["pixel buds"]),
        ("Sennheiser", ["sennheiser", "momentum"]),
        ("Soundcore", ["soundcore", "anker"]),
        ("Nothing", ["nothing ear", "nothing headphone", "cmf"]),
        ("Jabra", ["jabra"]),
        ("Skullcandy", ["skullcandy"]),
        ("Marshall", ["marshall"]),
        ("Audio-Technica", ["audio-technica", "ath-"]),
        ("Beyerdynamic", ["beyerdynamic"]),
        ("Bang & Olufsen", ["beoplay", "beosound", "bang & olufsen"]),
        ("Bowers & Wilkins", ["bowers", "px7", "px8"]),
        ("Huawei", ["huawei", "freebuds"]),
        ("Xiaomi", ["xiaomi", "redmi buds", "mi true wireless"]),
        ("OnePlus", ["oneplus"]),
        ("OPPO", ["oppo"]),
        ("realme", ["realme"]),
        ("Motorola", ["motorola", "moto buds"]),
        ("Edifier", ["edifier"]),
        ("Soundpeats", ["soundpeats"]),
        ("EarFun", ["earfun"]),
        ("1MORE", ["1more"]),
        ("QCY", ["qcy"]),
        ("TOZO", ["tozo"]),
        ("Baseus", ["baseus"]),
        ("UGREEN", ["ugreen"]),
        ("Technics", ["technics"]),
        ("Panasonic", ["panasonic"]),
        ("Philips", ["philips"]),
        ("AKG", ["akg"]),
        ("Shure", ["shure"]),
        ("Logitech", ["logitech"]),
        ("HyperX", ["hyperx"]),
        ("Razer", ["razer"]),
        ("SteelSeries", ["steelseries", "arctis"]),
        ("Ultimate Ears", ["ultimate ears", "wonderboom", "megaboom"]),
    ]

    /// Si le cambiaron el nombre. Sólo los fabricantes seguros: muchos aparatos traen el código de quien hizo su chip
    private static func brand(vendorId: String) -> String? {
        switch vendorId.lowercased().prefix(6) {
        case "0x054c", "0x012d": return "Sony"
        case "0x009e", "0x05a7": return "Bose"
        case "0x0075", "0x04e8": return "Samsung"
        case "0x0b0e", "0x0067": return "Jabra"
        case "0x0494": return "Sennheiser"
        case "0x18d1", "0x00e0": return "Google"
        default: return nil
        }
    }

    private static func kind(name: String, brand: String?) -> Kind? {
        func has(_ tokens: [String]) -> Bool { tokens.contains { matches(name, $0) } }
        if has(["speaker", "bocina", "altavoz", "boombox", "partybox", "soundlink", "wonderboom", "megaboom", "beosound", "srs-", "pill"]) { return .speaker }
        if brand == "JBL", has(["flip", "charge", "clip", "go", "xtreme", "pulse"]) { return .speaker }
        if name.contains("buds") || has(["wf-", "tws", "nothing ear", "true wireless", "tune beam", "tune flex", "in-ear", "powerbeats", "beatsx", "beats flex", "beats fit"]) { return .earbuds }
        if has(["wh-", "quietcomfort", "headphone", "headphones", "headset", "audífonos", "auriculares", "momentum", "ult wear", "px7", "px8", "ath-", "arctis"]) { return .overEar }
        return nil
    }

    /// La palabra completa, o el principio si termina en guion ("wh-1000XM5"): "go" no debe salir en "Google"
    private static func matches(_ name: String, _ token: String) -> Bool {
        let end = token.hasSuffix("-") ? "" : "(?![\\p{L}])"
        let pattern = "(?<![\\p{L}\\p{N}])" + NSRegularExpression.escapedPattern(for: token) + end
        return name.range(of: pattern, options: .regularExpression) != nil
    }
}

/// Un aparato del reporte de Bluetooth de macOS (`system_profiler SPBluetoothDataType`). Puro, con pruebas
struct BluetoothReportDevice: Equatable {
    var name: String
    var isConnected: Bool
    var fields: [String: String] = [:]

    var productId: String { fields["Product ID"] ?? "" }
    var vendorId: String { fields["Vendor ID"] ?? "" }
    private func battery(_ keys: String...) -> Int? {
        keys.lazy.compactMap { fields[$0] }.compactMap { Int($0.filter(\.isNumber)) }.first
    }
    var left: Int? { battery("Left Battery Level", "Battery Level (Left)") }
    var right: Int? { battery("Right Battery Level", "Battery Level (Right)") }
    var caseLevel: Int? { battery("Case Battery Level", "Battery Level (Case)") }
    /// La que se muestra en el ala; nil si el aparato no la reporta
    var primary: Int? { [left, right].compactMap { $0 }.max() ?? battery("Battery Level (Single)", "Battery Level", "Main Battery Level") }

    /// AirPods aunque les hayan cambiado el nombre. Las copias "… - Find My" no son las que se conectan
    var isAirPods: Bool {
        guard !name.hasSuffix("- Find My") else { return false }
        if HeadphoneAccessory.isApple(vendorId), AirPodsModel.known(productId: productId) != nil { return true }
        return name.localizedCaseInsensitiveContains("AirPods")
    }

    static func parse(_ report: String) -> [BluetoothReportDevice] {
        var devices: [BluetoothReportDevice] = []
        var isConnected: Bool?
        for line in report.components(separatedBy: .newlines) {
            let text = line.trimmingCharacters(in: .whitespaces)
            guard !text.isEmpty else { continue }
            let indent = line.prefix { $0 == " " }.count
            if indent < 10 {
                isConnected = text == "Connected:" ? true : (text == "Not Connected:" ? false : nil)
            } else if let connected = isConnected {
                if indent == 10, text.hasSuffix(":") {
                    devices.append(BluetoothReportDevice(name: String(text.dropLast()), isConnected: connected))
                } else if !devices.isEmpty, let colon = text.range(of: ": ") {
                    devices[devices.count - 1].fields[String(text[..<colon.lowerBound])] = String(text[colon.upperBound...]).trimmingCharacters(in: .whitespaces)
                }
            }
        }
        return devices
    }
}
