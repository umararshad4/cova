import AppKit

/// A row of things to launch: apps, files, folders, URLs and Shortcuts.
@MainActor
final class QuickActionsDroplet: Droplet, ObservableObject {
    let id = "quickActions"
    let title = L("Quick actions")
    let symbol = "square.grid.2x2"
    let summary = L("A row of apps, files or links, one click from the island.")

    let enabled = Pref(key: "quickActions.enabled", path: \Settings.quickActionsEnabled)

    var state = DropletState()

    /// One action, stored as a single string so it fits `@Stored`'s `[String]`.
    ///
    /// A path or a URL is all an action needs to be — `NSWorkspace.open` handles an app, a
    /// document, a folder, an `https://` link and a `shortcuts://` link identically, which is why
    /// there is no "kind" here to keep in sync with anything.
    struct Action: Identifiable, Equatable {
        let raw: String
        var id: String { raw }

        var url: URL? {
            raw.hasPrefix("/") ? URL(fileURLWithPath: raw) : URL(string: raw)
        }

        var title: String {
            guard let url else { return raw }
            if url.isFileURL {
                return url.deletingPathExtension().lastPathComponent
            }
            return url.host ?? raw
        }

        var icon: NSImage? {
            guard let url, url.isFileURL else { return nil }
            return NSWorkspace.shared.icon(forFile: url.path)
        }

        var symbol: String {
            guard let url else { return "questionmark" }
            if url.isFileURL { return "doc" }
            if url.scheme == "shortcuts" { return "square.stack.3d.down.right" }
            return "link"
        }
    }

    @Published private(set) var actions: [Action] = []

    func attach(to context: DropletContext) { state.context = context }

    func apply(_ settings: Settings) {
        actions = settings.quickActions.map(Action.init)
    }

    func start() {}
    func stop() {}

    func run(_ action: Action) {
        guard let url = action.url else { return }
        NSWorkspace.shared.open(url)
    }
}
