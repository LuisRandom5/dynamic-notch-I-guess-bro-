import SwiftUI

/// Dónde suena la música cuando no es en esta Mac: ícono y nombre del aparato, como en Spotify. Ocupa el lugar de las
/// barras, que ahí no tienen nada que seguir. Si hay duda entre varios aparatos, un clic deja elegir.
struct PlaybackDeviceLabel: View {
    @ObservedObject private var location = PlaybackLocation.shared
    var maxWidth: CGFloat = 116
    var alignment: Alignment = .trailing

    var body: some View {
        Group {
            if location.options.count > 1 {
                Menu {
                    Section(L("¿Dónde está sonando?")) {
                        ForEach(location.options) { option in
                            Button { location.choose(option) } label: { Label(option.name, systemImage: option.icon) }
                        }
                    }
                } label: { label }
                .menuStyle(.button)
                .buttonStyle(.plain)
                .menuIndicator(.hidden)
            } else {
                label
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: maxWidth, alignment: alignment)
        .help(L("Sonando en otro aparato"))
        .onAppear { location.refresh() }
        // Mientras se ve, se revisa si la música vuelve a esta Mac
        .modifier(NeedsLiveAudio(isActive: true))
    }

    private var label: some View {
        HStack(spacing: 4) {
            Image(systemName: location.device?.icon ?? "hifispeaker.fill")
                .font(.system(size: 10.5, weight: .semibold))
            Text(location.device?.name ?? L("Otro aparato"))
                .font(.system(size: 11, weight: .semibold))
                .lineLimit(1)
                .truncationMode(.tail)
        }
        // El gris de los otros botones de la isla, para no competir con la canción
        .foregroundColor(Color.white.opacity(0.55))
        .contentShape(Rectangle())
    }
}
