import SwiftUI
import CoreText

/// La hora como en la pantalla bloqueada de macOS: la fecha arriba, los números grandes y juntos, en 12 o 24 horas según la
/// Mac, y de vidrio o blancos según se elija.
struct LockClockView: View {
    let date: Date
    /// Lo que queda detrás, de 0 (oscuro) a 1 (blanco): sobre algo claro, el vidrio necesita sombra para leerse
    var backdrop: Double = 0
    @ObservedObject private var appState = AppState.shared
    @State private var hours = LockClock.formatter()

    private var day: String { date.formatted(.dateTime.weekday(.wide).day().month(.wide)) }

    var body: some View {
        let time = hours.string(from: date), glare = LockClock.glare(backdrop)
        VStack(spacing: -6) {
            if appState.usesGlassClock, GlassText.isAvailable {
                // La fecha es chica: con el mismo vidrio que la hora no se leería
                GlassText(layout: .of(day, font: NSFont.systemFont(ofSize: 21, weight: .semibold)), whiteness: min(1, appState.glassTextWhiteness + 0.35 + 0.25 * glare))
                GlassText(layout: .of(time, font: LockClock.numerals(size: 108, weight: appState.lockClockWeight)), whiteness: min(1, appState.glassTextWhiteness + 0.3 * glare))
                    .id(time)
                    .transition(.opacity)
            } else {
                // La sombra sólo aquí: sobre el vidrio lo aplana y pierde sus brillos
                Text(day).font(.system(size: 21, weight: .semibold)).shadow(color: .black.opacity(0.18), radius: 14, y: 2)
                Text(time)
                    .font(Font(LockClock.numerals(size: 108, weight: appState.lockClockWeight)))
                    .contentTransition(.numericText())
                    .shadow(color: .black.opacity(0.18), radius: 14, y: 2)
            }
        }
        .background {
            // Una mancha oscura muy difuminada, no una caja: no se nota que está
            Ellipse().fill(.black.opacity(0.62 * glare)).blur(radius: 46).padding(.horizontal, -70).padding(.vertical, -34)
        }
        .animation(.smooth(duration: 0.45), value: time)
        .animation(.easeInOut(duration: 0.6), value: glare)
        .foregroundStyle(.white.opacity(0.92))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(time), \(day)")
    }
}

enum LockClock {
    /// Cuánta ayuda necesita la hora: nada con fondos normales, toda sobre blanco
    static func glare(_ backdrop: Double) -> Double {
        let x = min(1, max(0, (backdrop - 0.42) / 0.38))
        return x * x * (3 - 2 * x)
    }

    static func formatter(locale: Locale = .autoupdatingCurrent) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.dateFormat = pattern(DateFormatter.dateFormat(fromTemplate: "jmm", options: 0, locale: locale) ?? "HH:mm")
        return formatter
    }

    /// Sin "a. m." ni "p. m.", igual que el reloj de macOS
    static func pattern(_ pattern: String) -> String {
        pattern.filter { !"abB".contains($0) }.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    enum Weight: String, CaseIterable, Identifiable {
        case thin = "Regular", medium = "Semibold", thick = "Heavy"
        var id: String { rawValue }
        var system: NSFont.Weight { self == .thin ? .regular : (self == .medium ? .semibold : .heavy) }
    }

    /// Los números que usa macOS en su reloj. Se leen de donde ya están en la Mac; si algún día faltan, la letra normal del
    /// sistema (nunca con cifras del mismo ancho: el 1 quedaba separado de los demás).
    static func numerals(size: CGFloat, weight: Weight) -> CTFont {
        faces[".SFSoftNumeric-\(weight.rawValue)"].map { CTFontCreateWithFontDescriptor($0, size, nil) }
            ?? NSFont.systemFont(ofSize: size, weight: weight.system)
    }

    private static let faces: [String: CTFontDescriptor] = {
        let file = URL(fileURLWithPath: "/System/Library/Fonts/ADTNumeric.ttc") as CFURL
        let all = CTFontManagerCreateFontDescriptorsFromURL(file) as? [CTFontDescriptor] ?? []
        return Dictionary(all.compactMap { face in
            (CTFontDescriptorCopyAttribute(face, kCTFontNameAttribute) as? String).map { ($0, face) }
        }, uniquingKeysWith: { first, _ in first })
    }()
}
