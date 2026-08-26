import Foundation

/// Countdown and Pomodoro, as a value type.
///
/// Pure so `--self-test` can drive it with a synthetic clock. Every interesting bug in a timer is a
/// boundary — the moment it hits zero, the moment a Pomodoro rolls into a break, the fourth one
/// that should be a long break — and none of those are testable if the clock is real.
struct TimerEngine: Equatable {
    enum Mode: String, Codable, CaseIterable {
        case countdown
        case pomodoro

        var title: String { self == .countdown ? "Timer" : "Pomodoro" }
    }

    enum Phase: String, Equatable {
        case idle
        case running
        case paused
        case work
        case shortBreak
        case longBreak

        var isActive: Bool { self != .idle && self != .paused }

        var label: String {
            switch self {
            case .idle: return "Ready"
            case .running: return "Timer"
            case .paused: return "Paused"
            case .work: return "Focus"
            case .shortBreak: return "Break"
            case .longBreak: return "Long break"
            }
        }
    }

    struct Settings: Equatable {
        var work: TimeInterval = 25 * 60
        var shortBreak: TimeInterval = 5 * 60
        var longBreak: TimeInterval = 15 * 60
        /// How many work intervals before the long break.
        var cycle = 4
    }

    var mode: Mode = .countdown
    var settings = Settings()
    private(set) var phase: Phase = .idle
    private(set) var remaining: TimeInterval = 0
    private(set) var total: TimeInterval = 0
    /// Completed work intervals in the current Pomodoro cycle.
    private(set) var completed = 0

    var fraction: Double {
        guard total > 0 else { return 0 }
        return min(max(1 - remaining / total, 0), 1)
    }

    /// `mm:ss`, or `h:mm:ss` past an hour. Never negative — a timer showing -0:01 reads as broken.
    var display: String {
        let seconds = Int(max(remaining, 0).rounded(.up))
        let hours = seconds / 3600
        let minutes = (seconds % 3600) / 60
        let secs = seconds % 60
        return hours > 0
            ? String(format: "%d:%02d:%02d", hours, minutes, secs)
            : String(format: "%d:%02d", minutes, secs)
    }

    // MARK: - Control

    mutating func start(_ duration: TimeInterval) {
        mode = .countdown
        total = max(duration, 1)
        remaining = total
        phase = .running
    }

    mutating func startPomodoro() {
        mode = .pomodoro
        completed = 0
        begin(.work)
    }

    mutating func pause() {
        guard phase.isActive else { return }
        phase = .paused
    }

    mutating func resume() {
        guard phase == .paused else { return }
        phase = mode == .countdown ? .running : resumedPomodoroPhase
    }

    mutating func reset() {
        phase = .idle
        remaining = 0
        total = 0
        completed = 0
    }

    /// Whichever Pomodoro phase the remaining time belongs to. Kept alongside `pause` rather than
    /// stored, so pausing cannot leave the phase and the duration disagreeing.
    private var resumedPomodoroPhase: Phase {
        if total == settings.longBreak { return .longBreak }
        if total == settings.shortBreak { return .shortBreak }
        return .work
    }

    private mutating func begin(_ next: Phase) {
        phase = next
        switch next {
        case .work: total = settings.work
        case .shortBreak: total = settings.shortBreak
        case .longBreak: total = settings.longBreak
        default: total = 0
        }
        remaining = total
    }

    /// What just happened, so the caller can play a sound or push a pill.
    enum Event: Equatable {
        case none
        case finished
        case phaseChanged(Phase)
    }

    /// Advances by `elapsed` seconds. Returns what the caller has to react to.
    @discardableResult
    mutating func tick(_ elapsed: TimeInterval) -> Event {
        guard phase.isActive, elapsed > 0 else { return .none }
        remaining -= elapsed
        guard remaining <= 0 else { return .none }

        switch mode {
        case .countdown:
            phase = .idle
            remaining = 0
            return .finished
        case .pomodoro:
            if phase == .work {
                completed += 1
                // The long break lands on the *cycle*th work interval, not the cycle+1th — an
                // off-by-one here means the long break never arrives.
                let next: Phase = completed % max(settings.cycle, 1) == 0 ? .longBreak : .shortBreak
                begin(next)
                return .phaseChanged(next)
            }
            begin(.work)
            return .phaseChanged(.work)
        }
    }
}
