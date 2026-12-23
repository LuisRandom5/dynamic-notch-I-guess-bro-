import AppKit
import SwiftUI

/// Diagnóstico (POST /debug/render-timer): dibuja cada estado del temporizador y del cronómetro en /tmp/dn_timer.png,
/// al tamaño que tienen en la isla.
@MainActor
enum TimerPanelRenderer {
    static func render() {
        func lap(_ index: Int, _ split: TimeInterval) -> StopwatchLap { .init(index: index, splitTime: split, totalTime: 0) }
        let states: [TimerPanelState] = [
            .init(progress: 5.0 / 60, minutes: 5).with(time: 300),
            .init(progress: 1, minutes: 90).with(time: 5400),
            .init(phase: .running, time: 192, progress: 0.64, endsAt: Date().addingTimeInterval(192)),
            .init(phase: .paused, time: 192, progress: 0.64),
            .init(phase: .finished, progress: 1),
            .init(mode: .stopwatch),
            .init(mode: .stopwatch, phase: .running, time: 83.4, progress: 0.39, laps: [lap(3, 25.1), lap(2, 31.8), lap(1, 26.5)]),
            .init(mode: .stopwatch, phase: .paused, time: 754.8, progress: 0.58),
        ]
        func card(_ state: TimerPanelState) -> some View {
            TimerPanel(state: state) { _ in }
                .padding(.horizontal, 4 + PlayerMetrics.paddingInternal)
                .padding(.top, 44)
                .padding(.bottom, PlayerMetrics.bottomPadding)
                .frame(width: PlayerMetrics.cardWidth, height: PlayerMetrics.cardHeight)
                .background(UnevenRoundedRectangle(bottomLeadingRadius: 40, bottomTrailingRadius: 40).fill(Color.black))
        }
        let sheet = VStack(spacing: 14) {
            ForEach(0..<(states.count / 2), id: \.self) { row in
                HStack(spacing: 14) { card(states[row * 2]); card(states[row * 2 + 1]) }
            }
        }
        .padding(16)
        .background(Color(white: 0.45))
        .environment(\.colorScheme, .dark)
        let renderer = ImageRenderer(content: sheet)
        renderer.scale = 2
        guard let image = renderer.nsImage, let tiff = image.tiffRepresentation,
              let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) else { return }
        try? png.write(to: URL(fileURLWithPath: "/tmp/dn_timer.png"))
    }
}

private extension TimerPanelState {
    func with(time: TimeInterval) -> TimerPanelState { var copy = self; copy.time = time; return copy }
}
