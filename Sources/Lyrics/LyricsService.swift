import Foundation

/// Fetches timed lyrics from LRCLIB.
///
/// Apple exposes no lyrics API — not for Music, not through MediaRemote — so there is no local
/// route to this at all. LRCLIB is community-contributed, needs no account and no key, and is the
/// same source every third-party lyrics app uses. Like the weather, it is **off by default**,
/// because it is the second and last thing in this app that talks to a server.
///
/// What leaves the Mac is a track title, an artist and a duration. That is not nothing, so the
/// settings pane says it plainly rather than burying it.
@MainActor
final class LyricsService {
    struct Track: Equatable {
        var title: String
        var artist: String
        var album: String
        var duration: TimeInterval
    }

    var onChange: (([LyricLine]) -> Void)?
    private(set) var lines: [LyricLine] = []
    private(set) var track: Track?

    /// Misses are cached too. Most tracks in a library are not on LRCLIB, and asking again every
    /// time one comes round on shuffle is both slow and rude.
    private var cache: [String: [LyricLine]] = [:]
    private var inFlight: String?

    static func key(_ track: Track) -> String {
        "\(track.artist)|\(track.title)|\(Int(track.duration))"
    }

    static func url(for track: Track) -> URL? {
        var components = URLComponents(string: "https://lrclib.net/api/get")
        components?.queryItems = [
            URLQueryItem(name: "artist_name", value: track.artist),
            URLQueryItem(name: "track_name", value: track.title),
            URLQueryItem(name: "album_name", value: track.album),
            URLQueryItem(name: "duration", value: String(Int(track.duration.rounded()))),
        ]
        return components?.url
    }

    /// Pure, so `--self-test` can feed it a recorded payload. Prefers synced lyrics; a plain-text
    /// body is deliberately *not* used, because unsynced lyrics in a notch is just a wall of text.
    nonisolated static func parse(_ data: Data) -> [LyricLine] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let synced = root["syncedLyrics"] as? String, !synced.isEmpty
        else { return [] }
        return LRC.parse(synced)
    }

    func update(for track: Track?) {
        guard let track, !track.title.isEmpty, !track.artist.isEmpty else {
            self.track = nil
            guard !lines.isEmpty else { return }
            lines = []
            onChange?([])
            return
        }
        guard track != self.track else { return }
        self.track = track

        let key = Self.key(track)
        if let cached = cache[key] {
            lines = cached
            onChange?(cached)
            return
        }
        lines = []
        onChange?([])
        fetch(track, key: key)
    }

    func clear() {
        track = nil
        lines = []
        onChange?([])
    }

    private func fetch(_ track: Track, key: String) {
        guard inFlight != key, let url = Self.url(for: track) else { return }
        inFlight = key
        Task { [weak self] in
            var request = URLRequest(url: url, timeoutInterval: 10)
            // LRCLIB asks clients to identify themselves, and being a good citizen of a free
            // service costs one header.
            request.setValue("Tyland/\(App.version) (https://github.com/)", forHTTPHeaderField: "User-Agent")
            let parsed: [LyricLine]
            if let (data, response) = try? await URLSession.shared.data(for: request),
               (response as? HTTPURLResponse)?.statusCode == 200 {
                parsed = Self.parse(data)
            } else {
                parsed = []
            }
            await MainActor.run { [weak self] in
                guard let self else { return }
                self.inFlight = nil
                // Cache the miss as well, so shuffle does not re-ask for every track without lyrics.
                self.cache[key] = parsed
                guard self.track.map(Self.key) == key else { return }
                self.lines = parsed
                self.onChange?(parsed)
            }
        }
    }
}
