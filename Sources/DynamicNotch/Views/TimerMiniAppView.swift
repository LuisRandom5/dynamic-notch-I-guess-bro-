import SwiftUI

// MARK: - Temporizador y cronómetro (mini app dentro de la isla)
// A la izquierda el tiempo, en un dial que se vacía (temporizador) o da una vuelta por minuto (cronómetro); a la
// derecha, en este orden, qué es, los ajustes y los botones. Sólo hay un botón de color: lo que toca hacer ahora.

/// Todo lo que se dibuja, sin depender del proveedor: así se puede revisar cada estado (TimerPanelRenderer)
struct TimerPanelState: Equatable {
    enum Phase: Equatable { case idle, running, paused, finished }
    var mode: TimerMode = .countdown
    var phase: Phase = .idle
    /// Lo que falta o lo que lleva
    var time: TimeInterval = 0
    var progress: Double = 0
    /// Minutos elegidos para el siguiente temporizador
    var minutes = 5
    var endsAt: Date?
    var laps: [StopwatchLap] = []
}

/// Minutos que se pueden elegir con − y +: de uno en uno al principio, a saltos después
enum TimerMinutes {
    static let presets = [1, 5, 10, 15, 25]
    static let range = 1...180

    static func step(_ minutes: Int, up: Bool) -> Int {
        // Al bajar cuenta el tramo del que se viene: 10 → 9, no 10 → 5
        let reference = up ? minutes : minutes - 1
        let size = reference < 10 ? 1 : (reference < 60 ? 5 : 15)
        let next = up ? (minutes / size + 1) * size : ((minutes - 1) / size) * size
        return min(range.upperBound, max(range.lowerBound, next))
    }

    static func label(_ minutes: Int) -> String {
        minutes < 60 ? "\(minutes) min" : (minutes % 60 == 0 ? "\(minutes / 60) h" : "\(minutes / 60) h \(minutes % 60) min")
    }
}

public struct TimerMiniAppOverlayView: View {
    @ObservedObject private var provider = TimerActivityProvider.shared
    @EnvironmentObject private var appState: AppState
    @AppStorage("timerSelectedMinutes") private var minutes = 5
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    public var onClose: () -> Void

    public init(onClose: @escaping () -> Void) {
        self.onClose = onClose
    }

    private var state: TimerPanelState {
        let phase: TimerPanelState.Phase = provider.isFinished ? .finished
            : (provider.isRunning ? .running : (provider.hasActiveSession ? .paused : .idle))
        let idleCountdown = phase == .idle && provider.mode == .countdown
        return TimerPanelState(
            mode: provider.mode, phase: phase,
            time: provider.mode == .stopwatch ? provider.stopwatchElapsed
                : (idleCountdown ? TimeInterval(minutes * 60) : provider.remainingTime),
            progress: idleCountdown ? min(1, Double(minutes) / 60) : (phase == .finished ? 1 : provider.progressRatio),
            minutes: minutes,
            endsAt: provider.mode == .countdown && phase == .running ? provider.endDate : nil,
            laps: provider.stopwatchLaps)
    }

    public var body: some View {
        TimerPanel(state: state) { action in
            switch action {
            case .close:
                onClose()
            case .minimize:
                appState.activeMiniAppOverlay = nil
                appState.collapse()
            case .select(let mode):
                animate { provider.selectMode(mode) }
                appState.hapticService.triggerSnap()
            case .setMinutes(let value):
                animate { minutes = value }
                appState.hapticService.triggerSnap()
            case .start:
                animate {
                    if provider.mode == .stopwatch { provider.startStopwatch() } else { startCountdown() }
                }
            case .toggle:
                animate { provider.togglePauseResume() }
            case .cancel:
                animate { provider.mode == .stopwatch ? provider.resetStopwatch() : provider.cancelTimer() }
            case .lap:
                animate { provider.recordLap() }
            case .addMinute:
                animate { provider.addTime(60) }
            case .restart:
                startCountdown()
            }
        }
        .padding(.horizontal, 4)
    }

    private func startCountdown() {
        provider.startTimer(duration: TimeInterval(minutes * 60), title: L("Temporizador"))
    }

    private func animate(_ change: () -> Void) {
        withAnimation(reduceMotion ? .easeOut(duration: 0.15) : .spring(response: 0.34, dampingFraction: 0.86), change)
    }
}

// MARK: - El panel

struct TimerPanel: View {
    enum Action {
        case close, minimize, select(TimerMode), setMinutes(Int), start, toggle, cancel, lap, addMinute, restart
    }

    let state: TimerPanelState
    let perform: (Action) -> Void

    private var tint: Color { state.phase == .finished ? DesignTokens.green : DesignTokens.orange }

    var body: some View {
        HStack(spacing: 20) {
            TimerDial(state: state, tint: tint)
                .frame(width: 112, height: 112)
            VStack(spacing: 0) {
                header.frame(height: 26)
                Spacer(minLength: 6)
                middle.frame(height: 32)
                Spacer(minLength: 6)
                actions.frame(height: 34)
            }
            .frame(height: 112)
        }
        .frame(maxHeight: .infinity)
    }

    // MARK: Qué es

    private var header: some View {
        HStack(spacing: 8) {
            if state.phase == .idle {
                modePicker
            } else {
                // Con algo en marcha no se cambia de modo: antes, al tocar el otro, se perdía la cuenta
                Label(L(state.mode.title), systemImage: state.mode == .countdown ? "timer" : "stopwatch")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundColor(.white.opacity(0.85))
            }
            Spacer(minLength: 0)
            if state.phase == .running || state.phase == .paused {
                iconButton("arrow.down.right.and.arrow.up.left", L("Dejarlo en la isla")) { perform(.minimize) }
            }
            iconButton("xmark", L("Cerrar")) { perform(.close) }
        }
    }

    private var modePicker: some View {
        HStack(spacing: 2) {
            ForEach(TimerMode.allCases) { mode in
                let isSelected = state.mode == mode
                Button { perform(.select(mode)) } label: {
                    Text(L(mode.title))
                        .font(.system(size: 12, weight: isSelected ? .semibold : .medium))
                        .foregroundColor(.white.opacity(isSelected ? 1 : 0.6))
                        .padding(.horizontal, 11)
                        .frame(height: 22)
                        .background(Capsule().fill(Color.white.opacity(isSelected ? 0.18 : 0)))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(2)
        .background(Capsule().fill(Color.white.opacity(0.08)))
    }

    private func iconButton(_ symbol: String, _ help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 9.5, weight: .bold))
                .foregroundColor(.white.opacity(0.65))
                .frame(width: 24, height: 24)
                .background(Circle().fill(Color.white.opacity(0.1)))
                .contentShape(Circle())
        }
        .buttonStyle(BouncyButtonStyle())
        .help(help)
        .accessibilityLabel(help)
    }

    // MARK: Ajustes

    @ViewBuilder
    private var middle: some View {
        switch (state.mode, state.phase) {
        case (.countdown, .idle): minutePicker
        case (.countdown, .running), (.countdown, .paused):
            HStack {
                caption(state.endsAt.map { String(format: L("Termina a las %@"), $0.formatted(date: .omitted, time: .shortened)) }
                        ?? L("En pausa"))
                Spacer(minLength: 0)
                Button { perform(.addMinute) } label: {
                    Text("+1 min")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(.white.opacity(0.9))
                        .padding(.horizontal, 12)
                        .frame(height: 26)
                        .background(Capsule().fill(Color.white.opacity(0.1)))
                        .contentShape(Capsule())
                }
                .buttonStyle(BouncyButtonStyle(scaleAmount: 0.94))
                .help(L("Agregar un minuto"))
            }
        case (.countdown, .finished):
            HStack { caption(L("Se acabó el tiempo")); Spacer(minLength: 0) }
        case (.stopwatch, _): laps
        }
    }

    private func caption(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 12, weight: .medium))
            .foregroundColor(.white.opacity(0.6))
            .lineLimit(1)
    }

    private var minutePicker: some View {
        HStack(spacing: 0) {
            stepButton("minus", up: false)
            ForEach(TimerMinutes.presets, id: \.self) { value in
                let isSelected = state.minutes == value
                Spacer(minLength: 0)
                Button { perform(.setMinutes(value)) } label: {
                    Text("\(value)")
                        .font(.system(size: 14, weight: isSelected ? .bold : .medium, design: .rounded))
                        .monospacedDigit()
                        .foregroundColor(isSelected ? DesignTokens.orange : .white.opacity(0.75))
                        .frame(width: 32, height: 32)
                        .background(Circle().fill(isSelected ? DesignTokens.orange.opacity(0.2) : .clear))
                        .contentShape(Circle())
                }
                .buttonStyle(BouncyButtonStyle())
                .accessibilityLabel(TimerMinutes.label(value))
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
            Spacer(minLength: 0)
            stepButton("plus", up: true)
        }
    }

    private func stepButton(_ symbol: String, up: Bool) -> some View {
        let next = TimerMinutes.step(state.minutes, up: up)
        return Button { perform(.setMinutes(next)) } label: {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .bold))
                .foregroundColor(.white.opacity(0.9))
                .frame(width: 32, height: 32)
                .background(Circle().fill(Color.white.opacity(0.1)))
                .contentShape(Circle())
        }
        .buttonStyle(BouncyButtonStyle())
        .disabled(next == state.minutes)
        .opacity(next == state.minutes ? 0.35 : 1)
        // Dejarlo presionado sigue avanzando
        .buttonRepeatBehavior(.enabled)
        .accessibilityLabel(up ? L("Más tiempo") : L("Menos tiempo"))
    }

    /// Las tres últimas vueltas; con tres o más, la más rápida en verde y la más lenta en rojo, como en el iPhone
    @ViewBuilder
    private var laps: some View {
        if state.laps.isEmpty {
            HStack {
                caption(state.phase == .idle ? L("Mide tiempos y marca vueltas") : L("Aún no hay vueltas"))
                Spacer(minLength: 0)
            }
        } else {
            let splits = state.laps.map(\.splitTime)
            let compares = splits.count >= 3
            HStack(spacing: 0) {
                ForEach(state.laps.prefix(3)) { lap in
                    let color: Color = !compares ? .white
                        : (lap.splitTime == splits.min() ? DesignTokens.green : (lap.splitTime == splits.max() ? DesignTokens.red : .white))
                    VStack(alignment: .leading, spacing: 1) {
                        Text("\(L("Vuelta")) \(lap.index)")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundColor(.white.opacity(0.55))
                        Text(TimerDial.digits(lap.splitTime) + TimerDial.tenths(lap.splitTime))
                            .font(.system(size: 13, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .foregroundColor(color)
                    }
                    .frame(width: 84, alignment: .leading)
                }
                Spacer(minLength: 0)
            }
        }
    }

    // MARK: Botones

    private var actions: some View {
        HStack(spacing: 8) {
            switch (state.mode, state.phase) {
            case (_, .idle):
                button(L("Iniciar"), primary: true) { perform(.start) }
            case (.countdown, .finished):
                button(L("Listo")) { perform(.cancel) }
                button(L("Repetir"), primary: true) { perform(.restart) }
            case (.countdown, _):
                button(L("Cancelar")) { perform(.cancel) }
                toggle
            case (.stopwatch, .running):
                button(L("Vuelta")) { perform(.lap) }
                toggle
            case (.stopwatch, _):
                button(L("Reiniciar")) { perform(.cancel) }
                toggle
            }
        }
    }

    private var toggle: some View {
        button(state.phase == .running ? L("Pausar") : L("Reanudar"), primary: true) { perform(.toggle) }
    }

    private func button(_ title: String, primary: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundColor(primary ? .black : .white)
                .frame(maxWidth: .infinity)
                .frame(height: 34)
                .background(Capsule().fill(primary ? tint : Color.white.opacity(0.14)))
                .contentShape(Capsule())
        }
        .buttonStyle(BouncyButtonStyle(scaleAmount: 0.96))
    }
}

// MARK: - El dial

private struct TimerDial: View {
    let state: TimerPanelState
    let tint: Color

    private var isDimmed: Bool { state.phase == .paused }

    var body: some View {
        ZStack {
            Circle().stroke(Color.white.opacity(0.12), lineWidth: 6)
            Circle()
                .trim(from: 0, to: max(0.0001, state.progress))
                .stroke(tint, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .opacity(isDimmed ? 0.45 : (state.progress > 0 ? 1 : 0))
            center
        }
        .padding(3)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L(state.mode.title))
        .accessibilityValue(state.phase == .finished ? L("Se acabó el tiempo") : digits)
    }

    @ViewBuilder
    private var center: some View {
        if state.phase == .finished {
            Image(systemName: "checkmark")
                .font(.system(size: 34, weight: .semibold))
                .foregroundColor(tint)
                .transition(.scale.combined(with: .opacity))
        } else {
            HStack(alignment: .firstTextBaseline, spacing: 0) {
                Text(digits)
                    .font(.system(size: 28, weight: .semibold, design: .rounded))
                    .contentTransition(.numericText())
                if state.mode == .stopwatch, state.time < 3600 {
                    Text(Self.tenths(state.time))
                        .font(.system(size: 16, weight: .semibold, design: .rounded))
                        .foregroundColor(.white.opacity(0.6))
                }
            }
            .monospacedDigit()
            .foregroundColor(.white.opacity(isDimmed ? 0.6 : 1))
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .padding(.horizontal, 11)
        }
    }

    /// El temporizador redondea hacia arriba: "0:01" hasta que de verdad se acaba
    private var digits: String { Self.digits(state.mode == .countdown ? state.time.rounded(.up) : state.time) }

    static func digits(_ time: TimeInterval) -> String {
        let seconds = Int(time)
        return seconds >= 3600
            ? String(format: "%d:%02d:%02d", seconds / 3600, seconds % 3600 / 60, seconds % 60)
            : String(format: "%d:%02d", seconds / 60, seconds % 60)
    }

    static func tenths(_ time: TimeInterval) -> String { ".\(Int((time * 10).rounded(.down)) % 10)" }
}
