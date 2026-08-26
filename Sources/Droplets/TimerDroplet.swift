import Foundation

/// Countdown and Pomodoro, in the island.
@MainActor
final class TimerDroplet: Droplet, ObservableObject {
    let id = "timer"
    let title = L("Timer")
    let symbol = "timer"
    let summary = L("A countdown or a Pomodoro cycle, counting down beside the notch.")

    let enabled = Pref(key: "timer.enabled", path: \Settings.timerEnabled)
    let slots = ["timer"]

    var state = DropletState()

    @Published private(set) var engine = TimerEngine()
    /// The duration the ruler is parked on, in seconds. Separate from the engine so scrubbing the
    /// ruler while a timer runs does not disturb it.
    @Published var pendingDuration: TimeInterval = 5 * 60

    private var token: Heartbeat.Token?
    private var lastTick = Date()

    func attach(to context: DropletContext) { state.context = context }

    func apply(_ settings: Settings) {
        engine.settings = TimerEngine.Settings(
            work: TimeInterval(settings.pomodoroWorkMinutes * 60),
            shortBreak: TimeInterval(settings.pomodoroShortBreakMinutes * 60),
            longBreak: TimeInterval(settings.pomodoroLongBreakMinutes * 60),
            cycle: settings.pomodoroCycle
        )
    }

    func start() { subscribe() }

    func stop() {
        unsubscribe()
        engine.reset()
        ctx.islands.withdraw(slot: "timer")
    }

    // MARK: - Control

    func startCountdown(_ seconds: TimeInterval) {
        engine.start(seconds)
        lastTick = Date()
        subscribe()
        publish()
    }

    func startPomodoro() {
        engine.startPomodoro()
        lastTick = Date()
        subscribe()
        publish()
    }

    func togglePause() {
        engine.phase == .paused ? engine.resume() : engine.pause()
        lastTick = Date()
        publish()
    }

    func reset() {
        engine.reset()
        ctx.islands.withdraw(slot: "timer")
    }

    /// One subscription, and only while something is actually counting. A timer that keeps a 4 Hz
    /// wakeup alive while idle is exactly the kind of thing the shared heartbeat exists to prevent.
    private func subscribe() {
        guard token == nil else { return }
        lastTick = Date()
        token = Heartbeat.shared.subscribe(.fast) { [weak self] in self?.tick() }
    }

    private func unsubscribe() {
        if let token { Heartbeat.shared.cancel(token) }
        token = nil
    }

    /// Wall-clock deltas rather than a fixed step: the heartbeat is coalesced by the OS and stops
    /// entirely across sleep, so counting ticks would drift and a timer set before closing the lid
    /// would come back with time still on it.
    private func tick() {
        let now = Date()
        let elapsed = now.timeIntervalSince(lastTick)
        lastTick = now
        guard engine.phase.isActive else {
            if engine.phase == .idle { unsubscribe() }
            return
        }
        switch engine.tick(elapsed) {
        case .none:
            break
        case .finished:
            ctx.sound.play(.fullyCharged)
            ctx.islands.withdraw(slot: "timer")
            unsubscribe()
        case .phaseChanged(let phase):
            ctx.sound.play(phase == .work ? .plugIn : .fullyCharged)
        }
        publish()
    }

    private func publish() {
        objectWillChange.send()
        guard engine.phase.isActive || engine.phase == .paused else {
            ctx.islands.withdraw(slot: "timer")
            return
        }
        ctx.islands.push(.timer(label: engine.phase.label, display: engine.display,
                                fraction: engine.fraction))
    }
}
