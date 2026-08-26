import AppKit

/// Everything installed, searchable, one keystroke from the island.
///
/// A plain directory scan rather than `NSMetadataQuery`: Spotlight's index can be disabled, is
/// rebuilt asynchronously after an OS update, and answers with a delay the first time. Walking four
/// known directories takes a few milliseconds off the main actor and is right every time.
@MainActor
final class LauncherDroplet: Droplet, ObservableObject {
    let id = "launcher"
    let title = L("Launcher")
    let symbol = "square.grid.3x3"
    let summary = L("Find and open any app without leaving what you are doing.")

    let enabled = Pref(key: "launcher.enabled", path: \Settings.launcherEnabled)

    var state = DropletState()

    struct App: Identifiable, Equatable {
        let url: URL
        var id: String { url.path }
        var name: String { url.deletingPathExtension().lastPathComponent }
    }

    @Published private(set) var apps: [App] = []
    @Published var query = ""

    private static let roots = [
        "/Applications",
        "/Applications/Utilities",
        "/System/Applications",
        "/System/Applications/Utilities",
    ]

    func attach(to context: DropletContext) { state.context = context }

    func start() { rescan() }

    func stop() {
        apps = []
        query = ""
    }

    func rescan() {
        let roots = Self.roots
        Task.detached(priority: .utility) {
            let manager = FileManager.default
            var found: [URL] = []
            for root in roots {
                guard let names = try? manager.contentsOfDirectory(atPath: root) else { continue }
                for name in names where name.hasSuffix(".app") {
                    found.append(URL(fileURLWithPath: root).appendingPathComponent(name))
                }
            }
            let sorted = found
                .map(App.init)
                .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
            await MainActor.run { [weak self] in self?.apps = sorted }
        }
    }

    /// Subsequence matching, the way every launcher works: "ppr" finds Preview. Scored so an exact
    /// prefix beats a scattered match, because "ma" should find Mail before Activity Monitor.
    nonisolated static func score(_ name: String, query: String) -> Int? {
        guard !query.isEmpty else { return 0 }
        let haystack = Array(name.lowercased())
        let needle = Array(query.lowercased())
        var index = 0
        var firstHit: Int?
        var runs = 0
        var lastHit = -2
        for (position, character) in haystack.enumerated() {
            guard index < needle.count, character == needle[index] else { continue }
            if firstHit == nil { firstHit = position }
            if position == lastHit + 1 { runs += 1 }
            lastHit = position
            index += 1
        }
        guard index == needle.count else { return nil }
        // Lower is better: an early start and a long unbroken run win.
        return (firstHit ?? 0) * 4 - runs * 3
    }

    private struct Ranked {
        let app: App
        let score: Int
    }

    var results: [App] {
        let needle = query.trimmingCharacters(in: .whitespaces)
        guard !needle.isEmpty else { return apps }
        var ranked: [Ranked] = []
        for app in apps {
            guard let score = Self.score(app.name, query: needle) else { continue }
            ranked.append(Ranked(app: app, score: score))
        }
        ranked.sort { left, right in
            left.score == right.score ? left.app.name < right.app.name : left.score < right.score
        }
        return ranked.map(\.app)
    }

    func launch(_ app: App) {
        NSWorkspace.shared.open(app.url)
        query = ""
    }
}
