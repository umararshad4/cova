import Foundation

/// Now Playing: artwork, title, scrubber and transport, via the MediaRemote helper process.
///
/// The helper-versus-AppleScript decision stays inside `MediaService`. Exposing "which backend" on
/// the droplet would put a MediaRemote implementation detail into every future droplet's
/// vocabulary, and the whole point of the fallback is that nothing above it has to care.
@MainActor
final class MediaDroplet: Droplet {
    let id = "media"
    let title = L("Now Playing")
    let symbol = "music.note"
    let summary = L("Artwork, title, a scrubber and transport controls for whatever is playing.")

    let enabled = Pref(key: "showNowPlaying", path: \Settings.showNowPlaying)
    let killSwitch: FeatureFlags.Feature? = .mediaHelper
    let slots = ["nowPlaying"]

    var state = DropletState()

    private let service = MediaService()

    /// What the island's transport buttons and the swipe gestures drive.
    var isPlaying: Bool { service.state.isPlaying }
    func send(_ command: MediaCommand) { service.send(command) }
    func seek(to seconds: Double) { service.seek(to: seconds) }

    func attach(to context: DropletContext) {
        state.context = context

        service.onUpdate = { [weak self] mediaState in
            guard let self else { return }
            self.ctx.islands.each { $0.media = mediaState }
            // The island carries music only while there is a track to show.
            if mediaState.hasTrack {
                self.ctx.islands.push(.nowPlaying)
            } else {
                self.ctx.islands.withdraw(slot: "nowPlaying")
            }
            // Playback starting or stopping is what gates the audio tap.
            self.ctx.presentationChanged()
        }
    }

    func apply(_ settings: Settings) {
        // Both are only read inside `start()`, so a change needs a real restart — but only if it
        // is already running, or the first pass would restart a service that never started.
        let wantsFallback = !ctx.flags.isEnabled(.mediaHelper)
        guard service.preferredApp != settings.musicApp || service.forceFallback != wantsFallback
        else { return }
        service.preferredApp = settings.musicApp
        service.forceFallback = wantsFallback
        if isRunning { service.restart() }
    }

    func start() { service.start() }

    func stop() {
        service.stop()
        ctx.islands.each { $0.media = nil }
    }
}
