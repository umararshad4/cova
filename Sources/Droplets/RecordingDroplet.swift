import Foundation

/// Indicators for the microphone, camera and screen recording being in use by any app.
@MainActor
final class RecordingDroplet: Droplet {
    let id = "recording"
    let title = L("Mic, camera and recording")
    let symbol = "record.circle"
    let summary = L("Lights an indicator when another app is using your microphone, camera or screen.")

    let enabled = Pref(key: "showRecording", path: \Settings.showRecording)
    let requiredPermissions: [Permission] = [.camera]
    let slots = RecordingKind.allCases.map { Activity.recording($0).slot }
    let legacySkipToken: String? = "activities"

    var state = DropletState()

    private let source: ActivitySource

    init(source: ActivitySource) { self.source = source }

    func attach(to context: DropletContext) {
        state.context = context

        source.onRecording = { [weak self] kind, active in
            guard let self, self.isRunning else { return }
            if active {
                self.ctx.islands.push(.recording(kind))
            } else {
                self.ctx.islands.withdraw(slot: Activity.recording(kind).slot)
            }
            if kind == .microphone { self.ctx.sound.play(active ? .micUnmute : .micMute) }
        }
    }

    func start() {
        source.retain(id)
        source.setPollingEnabled(ctx.effectsActive)
    }

    func stop() {
        // Before releasing: the source may keep running for Focus, and camera polling has no other
        // consumer, so it has to be switched off explicitly rather than by the service stopping.
        source.setPollingEnabled(false)
        source.release(id)
    }

    /// Camera and screen-recording detection is a poll on the shared heartbeat. It has no business
    /// running behind a hidden island.
    func presentationDidChange() {
        guard isRunning else { return }
        source.setPollingEnabled(ctx.effectsActive)
    }
}
