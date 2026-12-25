import SwiftUI
import UniformTypeIdentifiers

/// Ajustes › General › "Según la app": cómo se acomoda la isla en cada una
struct AppIslandSettings: View {
    @EnvironmentObject var appState: AppState

    var body: some View {
        ForEach(rows, id: \.id) { row in
            HStack(spacing: 10) {
                Image(nsImage: row.icon).resizable().frame(width: 22, height: 22)
                Text(row.name)
                Spacer()
                Picker("", selection: style(of: row.id)) {
                    ForEach(IslandAppStyle.allCases) { Text(L($0.title)).tag($0) }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .fixedSize()
                Button { appState.islandStyleByApp[row.id] = nil } label: { Image(systemName: "minus.circle") }
                    .buttonStyle(.borderless)
                    .help(L("Volver a automático"))
            }
        }
        HStack {
            Text(L("Sin elegir nada, la isla se acomoda sola."))
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer()
            Menu(L("Agregar app")) {
                ForEach(candidates, id: \.id) { app in
                    Button { add(app.id) } label: { Label { Text(app.name) } icon: { Image(nsImage: app.icon) } }
                }
                Divider()
                Button(L("Elegir otra…")) { chooseFromDisk() }
            }
            .fixedSize()
        }
    }

    private struct Row { let id: String; let name: String; let icon: NSImage }

    private var rows: [Row] {
        appState.islandStyleByApp.keys.map(Self.row).sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// Las que tienes abiertas y aún no están en la lista
    private var candidates: [Row] {
        let ids = Set(NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }.compactMap(\.bundleIdentifier))
        return ids.subtracting(appState.islandStyleByApp.keys).map(Self.row)
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    private static func row(_ id: String) -> Row {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else {
            return Row(id: id, name: id, icon: NSWorkspace.shared.icon(for: .application))
        }
        let icon = NSWorkspace.shared.icon(forFile: url.path)
        icon.size = NSSize(width: 18, height: 18)
        let name = FileManager.default.displayName(atPath: url.path)
        return Row(id: id, name: name.hasSuffix(".app") ? String(name.dropLast(4)) : name, icon: icon)
    }

    private func style(of id: String) -> Binding<IslandAppStyle> {
        Binding(get: { appState.islandStyleByApp[id] ?? .automatic }, set: { appState.islandStyleByApp[id] = $0 })
    }

    private func add(_ id: String) { appState.islandStyleByApp[id] = .automatic }

    private func chooseFromDisk() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        guard panel.runModal() == .OK, let url = panel.url, let id = Bundle(url: url)?.bundleIdentifier else { return }
        add(id)
    }
}
