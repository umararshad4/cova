import Foundation

/// Timed lyrics for whatever is playing.
@MainActor
final class LyricsDroplet: Droplet, ObservableObject {
    let id = "lyrics"
    let title = L("Lyrics")
    let symbol = "quote.bubble"
    let summary = L("Timed lyrics for what is playing, from LRCLIB. Sends the track title and artist.")

    let enabled = Pref(key: "lyrics.enabled", path: \Settings.lyricsEnabled)
    /// Playback is the only thing it has to work with.
    var dependsOn: (any Droplet)? { DropletRegistry.media }

    var state = DropletState()

    @Published private(set) var lines: [LyricLine] = []

    private let service = LyricsService()
    private var token: Heartbeat.Token?

    func attach(to context: DropletContext) {
        state.context = context
        service.onChange = { [weak self] lines in self?.lines = lines }
    }

    func start() {
        // Slow: a track change is the only thing that matters, and that does not happen at 4 Hz.
        token = Heartbeat.shared.subscribe(.slow) { [weak self] in self?.sync() }
        sync()
    }

    func stop() {
        if let token { Heartbeat.shared.cancel(token) }
        token = nil
        service.clear()
        lines = []
    }

    private func sync() {
        guard let media = ctx.islands.primary?.coordinator.media, media.hasTrack else {
            service.update(for: nil)
            return
        }
        service.update(for: LyricsService.Track(
            title: media.title, artist: media.artist,
            album: media.album, duration: media.duration
        ))
    }

    /// The line showing now, and the next one — what the widget draws.
    func current(at position: TimeInterval) -> (now: String, next: String?)? {
        guard let index = LRC.index(at: position, in: lines) else {
            return lines.isEmpty ? nil : ("", lines.first?.text)
        }
        let next = index + 1 < lines.count ? lines[index + 1].text : nil
        return (lines[index].text, next)
    }
}
