import SwiftUI

/// ¿Hay barras de sonido a la vista? Escuchar el audio de la Mac sólo tiene sentido si alguien las ve: sin ellas (la isla
/// con la pura portada, guardada, en pantalla completa o con la pantalla apagada) se suelta la captura, y con ella el
/// punto morado y el gasto de analizar el sonido. Sólo en el hilo principal.
final class LiveAudioDemand {
    static let shared = LiveAudioDemand()

    enum Place { case island, lockScreen }

    private var users: [UUID: Place] = [:]
    private var screenObserver: NSObjectProtocol?
    var onChange: (() -> Void)?

    private init() {
        screenObserver = NotificationCenter.default.addObserver(forName: SystemIdleState.didChange, object: nil, queue: .main) { [weak self] _ in
            self?.onChange?()
        }
    }

    var isNeeded: Bool {
        Self.isNeeded(places: Set(users.values), isAsleep: SystemIdleState.isDisplayOff, isLocked: SystemIdleState.isScreenLocked,
                      isIslandHidden: NotchWindowManager.shared.isHiddenForFullScreen)
    }

    static func isNeeded(places: Set<Place>, isAsleep: Bool, isLocked: Bool, isIslandHidden: Bool) -> Bool {
        guard !isAsleep else { return false }
        return isLocked ? places.contains(.lockScreen) : places.contains(.lockScreen) || (places.contains(.island) && !isIslandHidden)
    }

    func set(_ id: UUID, _ place: Place?) {
        guard users[id] != place else { return }
        users[id] = place
        onChange?()
    }
}

/// Lo que se mueve con la música lo dice mientras está a la vista
struct NeedsLiveAudio: ViewModifier {
    let isActive: Bool
    var place = LiveAudioDemand.Place.island
    @State private var id = UUID()

    func body(content: Content) -> some View {
        content
            .onAppear { LiveAudioDemand.shared.set(id, isActive ? place : nil) }
            .onChange(of: isActive) { _, active in LiveAudioDemand.shared.set(id, active ? place : nil) }
            .onDisappear { LiveAudioDemand.shared.set(id, nil) }
    }
}
