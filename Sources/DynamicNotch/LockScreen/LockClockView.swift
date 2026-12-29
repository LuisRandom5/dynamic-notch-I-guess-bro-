import SwiftUI
import CoreText

/// La hora como en la pantalla bloqueada de macOS: la fecha arriba, los números grandes y juntos, y en 12 o 24 horas según
/// la Mac.
struct LockClockView: View {
    let date: Date
    @State private var hours = LockClock.formatter()

    var body: some View {
        VStack(spacing: -6) {
            Text(date, format: .dateTime.weekday(.wide).day().month(.wide))
                .font(.system(size: 21, weight: .semibold))
            Text(hours.string(from: date))
                .font(LockClock.font(size: 108))
                .contentTransition(.numericText())
                .animation(.smooth(duration: 0.45), value: hours.string(from: date))
        }
        .foregroundStyle(.white.opacity(0.92))
        .shadow(color: .black.opacity(0.18), radius: 14, y: 2)
        .accessibilityElement(children: .combine)
    }
}

enum LockClock {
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

    /// Los números que usa macOS en su reloj. Se leen de donde ya están en la Mac; si algún día faltan, la letra normal del
    /// sistema (nunca con cifras del mismo ancho: el 1 quedaba separado de los demás).
    static func font(size: CGFloat) -> Font {
        numerals.map { Font(CTFontCreateWithFontDescriptor($0, size, nil)) } ?? .system(size: size, weight: .semibold)
    }

    private static let numerals: CTFontDescriptor? = {
        let file = URL(fileURLWithPath: "/System/Library/Fonts/ADTNumeric.ttc") as CFURL
        let faces = CTFontManagerCreateFontDescriptorsFromURL(file) as? [CTFontDescriptor] ?? []
        return faces.first { CTFontDescriptorCopyAttribute($0, kCTFontNameAttribute) as? String == ".SFSoftNumeric-Semibold" }
    }()
}
