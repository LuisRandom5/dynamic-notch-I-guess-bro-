import AppKit
import Combine

/// El instante en que otra app pasa al frente. Lo que en la isla se mueve sin parar (las barritas, el logo de Claude) se queda
/// quieto mientras: con el Organizador Visual encendido, macOS congela unas décimas las ventanas que se están actualizando justo
/// ahí, y todo lo demás de la isla (una bolita que se guarda, un ala que se recoge) se veía como un corte.
///
/// Medido con ventanas de prueba, cambiando entre dos apps: moviéndose, 6 cortes de cada 10; quietas, 1 de cada 20. No
/// importa cómo se dibujen (SwiftUI, Canvas o capas), ni el nivel o el comportamiento de la ventana.
final class AppSwitch: ObservableObject {
    static let shared = AppSwitch()

    static let holdTime: TimeInterval = 0.5

    @Published private(set) var isHappening = false
    private var observers: [NSObjectProtocol] = []
    private var end: DispatchWorkItem?

    private init() {
        // La que se quita avisa un poco antes que la que llega
        observers = [NSWorkspace.didDeactivateApplicationNotification, NSWorkspace.didActivateApplicationNotification].map { name in
            NSWorkspace.shared.notificationCenter.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in self?.begin() }
        }
    }

    private func begin() {
        end?.cancel()
        if !isHappening { isHappening = true }
        let work = DispatchWorkItem { [weak self] in self?.isHappening = false }
        end = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.holdTime, execute: work)
    }
}
