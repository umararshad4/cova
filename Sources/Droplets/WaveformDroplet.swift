import Foundation

/// The live audio waveform beside Now Playing — real output levels via a CoreAudio process tap.
///
/// The tap is the most expensive thing in the app, so it is gated on four things at once and
/// re-evaluated on every presentation change rather than left running.
@MainActor
final class WaveformDroplet: Droplet {
    let id = "waveform"
    let title = L("Live waveform")
    let symbol = "waveform"
    let summary = L("Draws what is actually coming out of the speakers, not a canned animation.")

    let enabled = Pref(key: "showWaveform", path: \Settings.showWaveform)
    let isPro = true
    let killSwitch: FeatureFlags.Feature? = .audioTap
    let requiredPermissions: [Permission] = [.audioCapture]

    /// Nothing to draw when nothing is playing.
    var dependsOn: (any Droplet)? { media }

    var state = DropletState()

    private let media: MediaDroplet
    private let service = AudioTapService()

    init(media: MediaDroplet) { self.media = media }

    func attach(to context: DropletContext) {
        state.context = context
        service.onLevels = { [weak self] levels in
            self?.ctx.islands.setLevels(levels)
        }
    }

    /// `setRunning` only tracks whether the droplet is *permitted* to draw. Whether the tap is
    /// actually running is a second question, answered here, because an island that is hidden or
    /// collapsed must not keep a process tap alive.
    func presentationDidChange() {
        guard isRunning, !ctx.islands.isEmpty else { return }
        // One tap feeds every island, so it runs while *any* of them is drawing a waveform.
        if ctx.effectsActive, media.isPlaying, ctx.islands.anyWaveformVisible {
            service.start()
        } else {
            service.stop()
            ctx.islands.setLevels([])
        }
    }

    func start() { presentationDidChange() }

    func stop() {
        service.stop()
        ctx.islands.setLevels([])
    }
}
