import SwiftUI

/// ¿Hay barras de sonido a la vista? Escuchar el audio de la Mac sólo tiene sentido si alguien las ve: sin ellas (la isla
/// con la pura portada, guardada, en pantalla completa o con la pantalla apagada) se suelta la captura, y con ella el
/// punto morado y el gasto de analizar el sonido. Con la Mac bloqueada nunca se escucha: ahí no hay barras.
/// Sólo en el hilo principal.
final class LiveAudioDemand {
    static let shared = LiveAudioDemand()

    private var users: Set<UUID> = []
    private var screenObserver: NSObjectProtocol?
    var onChange: (() -> Void)?

    private init() {
        screenObserver = NotificationCenter.default.addObserver(forName: SystemIdleState.didChange, object: nil, queue: .main) { [weak self] _ in
            self?.onChange?()
        }
    }

    var isNeeded: Bool {
        Self.isNeeded(hasBars: !users.isEmpty, isAsleep: SystemIdleState.isDisplayOff, isLocked: SystemIdleState.isScreenLocked,
                      isIslandHidden: NotchWindowManager.shared.isHiddenForFullScreen)
    }

    static func isNeeded(hasBars: Bool, isAsleep: Bool, isLocked: Bool, isIslandHidden: Bool) -> Bool {
        hasBars && !isAsleep && !isLocked && !isIslandHidden
    }

    func set(_ id: UUID, isUsing: Bool) {
        guard users.contains(id) != isUsing else { return }
        if isUsing { users.insert(id) } else { users.remove(id) }
        onChange?()
    }
}

/// Lo que se mueve con la música lo dice mientras está a la vista
struct NeedsLiveAudio: ViewModifier {
    let isActive: Bool
    @State private var id = UUID()

    func body(content: Content) -> some View {
        content
            .onAppear { LiveAudioDemand.shared.set(id, isUsing: isActive) }
            .onChange(of: isActive) { _, active in LiveAudioDemand.shared.set(id, isUsing: active) }
            .onDisappear { LiveAudioDemand.shared.set(id, isUsing: false) }
    }
}
