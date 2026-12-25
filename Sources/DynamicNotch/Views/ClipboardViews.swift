import SwiftUI
import AppKit

// MARK: - En la repisa

/// "Archivos | Copiado", en el lugar del título de la repisa
struct ShelfPageSwitch: View {
    @ObservedObject var clipboard: ClipboardHistory
    let page: ClipboardHistory.Page

    var body: some View {
        HStack(spacing: 2) {
            option("Archivos", .files)
            option("Copiado", .copied)
        }
    }

    private func option(_ title: String, _ value: ClipboardHistory.Page) -> some View {
        Button {
            withAnimation(.easeOut(duration: 0.16)) { clipboard.page = value }
        } label: {
            Text(L(title))
                .font(.system(size: 10.5, weight: .bold, design: .rounded))
                .foregroundColor(Color.white.opacity(page == value ? 0.92 : 0.50))
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(Capsule().fill(Color.white.opacity(page == value ? 0.14 : 0)))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(page == value ? .isSelected : [])
    }
}

/// Mismas tarjetas y medidas que los archivos
struct ClipboardShelfPage: View {
    @ObservedObject var clipboard: ClipboardHistory

    var body: some View {
        if clipboard.entries.isEmpty {
            empty
        } else {
            VStack(spacing: 6) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(clipboard.entries) { ClipboardCard(entry: $0) }
                    }
                    .padding(.horizontal, 4)
                    .padding(.vertical, 4)
                }
                .frame(height: 88)

                Text(clipboard.access == .allowed ? L("Clic para volver a copiar • Clic derecho para opciones")
                                                  : L("Falta un permiso para guardar lo nuevo: míralo en Ajustes › Repisa"))
                    .font(.system(size: 9.8, weight: .regular, design: .rounded))
                    .foregroundColor(Color.white.opacity(0.45))
                    .padding(.top, 2)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var empty: some View {
        VStack(spacing: 5) {
            Image(systemName: "doc.on.clipboard")
                .font(.system(size: 18, weight: .semibold))
                .foregroundColor(DesignTokens.blue)
                .frame(width: 38, height: 38)
                .background(Circle().fill(DesignTokens.blue.opacity(0.10)))
            Text(clipboard.access == .allowed ? L("Aquí sale lo que copies") : L("Falta un permiso de macOS"))
                .font(.system(size: 13, weight: .semibold, design: .rounded))
                .foregroundColor(.white)
            if clipboard.access == .allowed {
                Text(L("Textos, enlaces e imágenes, listos para volver a copiarlos"))
                    .font(.system(size: 10.5))
                    .foregroundColor(Color.white.opacity(0.50))
            } else {
                Button { clipboard.openPermission() } label: {
                    Text(L("Abrir Ajustes del Sistema"))
                        .font(.system(size: 10.5, weight: .medium, design: .rounded))
                        .foregroundColor(DesignTokens.blue)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 4.5)
                        .background(Capsule().fill(DesignTokens.blue.opacity(0.10)))
                }
                .buttonStyle(.plain)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(RoundedRectangle(cornerRadius: 26, style: .continuous).fill(Color.white.opacity(0.025)))
        .overlay(RoundedRectangle(cornerRadius: 26, style: .continuous).strokeBorder(Color.white.opacity(0.08), lineWidth: 0.8))
        .onAppear { clipboard.refreshAccess() }
    }
}

private struct ClipboardCard: View {
    let entry: ClipboardEntry
    @State private var isHovered = false
    @State private var justCopied = false

    var body: some View {
        VStack(spacing: 4) {
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            Text(justCopied ? L("Copiado") : ClipboardHistory.age(of: entry.date))
                .font(.system(size: 8.5, weight: justCopied ? .bold : .regular, design: .rounded))
                .foregroundColor(justCopied ? DesignTokens.blue : Color.white.opacity(0.48))
        }
        .padding(6)
        .frame(width: 80, height: 80)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.white.opacity(isHovered ? 0.09 : 0.03))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(isHovered ? DesignTokens.blue.opacity(0.70) : Color.white.opacity(0.06), lineWidth: 1)
        )
        .scaleEffect(isHovered ? 1.03 : 1.0)
        .animation(.spring(response: 0.22, dampingFraction: 0.78), value: isHovered)
        .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .onHover { isHovered = $0 }
        .onTapGesture { copy() }
        .contextMenu {
            Button(L("Copiar")) { copy() }
            if entry.kind == .link, case .text(let text) = entry.content,
               let url = URL(string: text.trimmingCharacters(in: .whitespacesAndNewlines)) {
                Button(L("Abrir enlace")) { NSWorkspace.shared.open(url) }
            }
            Divider()
            Button(L("Quitar"), role: .destructive) {
                withAnimation(.spring(response: 0.32, dampingFraction: 0.80)) { ClipboardHistory.shared.remove(entry) }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(entry.title)
        .accessibilityHint(L("Volver a copiar"))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { copy() }
    }

    @ViewBuilder
    private var content: some View {
        switch entry.kind {
        case .image:
            if let thumbnail = entry.thumbnail {
                Image(nsImage: thumbnail)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(width: 66, height: 50)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            } else {
                Image(systemName: "photo").font(.system(size: 20)).foregroundColor(DesignTokens.blue)
            }
        case .link:
            VStack(spacing: 6) {
                Image(systemName: "link").font(.system(size: 17, weight: .semibold)).foregroundColor(DesignTokens.blue)
                Text(entry.title)
                    .font(.system(size: 10, weight: .semibold, design: .rounded))
                    .foregroundColor(.white)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
        case .text:
            Text(entry.title)
                .font(.system(size: 10, weight: .medium, design: .rounded))
                .foregroundColor(Color.white.opacity(0.88))
                .lineLimit(4)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }

    private func copy() {
        ClipboardHistory.shared.copy(entry)
        if AppState.shared.enableShelfHaptics { AppState.shared.hapticService.triggerSnap() }
        withAnimation(.easeOut(duration: 0.12)) { justCopied = true }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
            withAnimation(.easeOut(duration: 0.2)) { justCopied = false }
        }
    }
}

// MARK: - En el panel del ícono de la barra de menús

struct ClipboardPanelSection: View {
    static let visibleRows = 5
    @ObservedObject var clipboard = ClipboardHistory.shared
    let close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(L("Lo último que copiaste"))
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 8)
                .padding(.top, 2)
            if clipboard.access != .allowed {
                ClipboardPanelRow(icon: "lock", title: L("Falta un permiso de macOS")) {
                    close()
                    clipboard.openPermission()
                }
            } else if clipboard.entries.isEmpty {
                Text(L("Aquí sale lo que copies"))
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
            }
            ForEach(clipboard.entries.prefix(Self.visibleRows)) { entry in
                ClipboardPanelRow(icon: icon(entry.kind), thumbnail: entry.thumbnail, title: entry.title) {
                    clipboard.copy(entry)
                    close()
                }
            }
        }
        .padding(6)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.primary.opacity(0.07)))
        .onAppear { clipboard.refreshAccess() }
    }

    private func icon(_ kind: ClipboardEntry.Kind) -> String {
        switch kind {
        case .text: return "text.alignleft"
        case .link: return "link"
        case .image: return "photo"
        }
    }
}

private struct ClipboardPanelRow: View {
    let icon: String
    var thumbnail: NSImage? = nil
    let title: String
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 9) {
                if let thumbnail {
                    Image(nsImage: thumbnail).resizable().aspectRatio(contentMode: .fill)
                        .frame(width: 18, height: 18)
                        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                } else {
                    Image(systemName: icon).font(.system(size: 12)).frame(width: 18)
                        .foregroundStyle(hovering ? Color.white : Color.secondary)
                }
                Text(title).font(.system(size: 13)).lineLimit(1).truncationMode(.tail)
                Spacer(minLength: 0)
            }
            .foregroundStyle(hovering ? Color.white : Color.primary)
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(hovering ? Color.accentColor : Color.clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}
