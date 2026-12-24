import SwiftUI
import AppKit

/// Duplicación del iPhone, la app de macOS (15 o posterior)
enum PhoneMirroring {
    static let bundleId = "com.apple.ScreenContinuity"

    /// nil si esta Mac no la trae: el botón y su ajuste no se muestran
    static let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleId)

    @MainActor static func open() {
        guard let appURL else { return }
        NSWorkspace.shared.openApplication(at: appURL, configuration: NSWorkspace.OpenConfiguration()) { _, error in
            if let error { DNDLogger.log("PhoneMirroring: no se pudo abrir: \(error.localizedDescription)") }
        }
    }
}

/// Acceso directo junto al del temporizador, en la isla abierta. A diferencia de las mini apps no abre nada dentro
/// de la isla: la cierra y abre otra app.
struct PhoneMirroringButton: View {
    @EnvironmentObject var appState: AppState

    var body: some View {
        if appState.pinPhoneMirroringInNotch, PhoneMirroring.appURL != nil {
            Button(action: {
                appState.hapticService.triggerSnap()
                PhoneMirroring.open()
                appState.collapse()
            }) {
                Image(systemName: "iphone")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(Color.white.opacity(0.55))
                    .frame(width: 22, height: 16)
                    .background(Capsule().fill(Color.white.opacity(0.07)))
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .help(L("Duplicación del iPhone"))
            .accessibilityLabel(L("Duplicación del iPhone"))
        }
    }
}
