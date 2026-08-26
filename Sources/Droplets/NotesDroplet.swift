import Foundation

/// A scratch pad that survives relaunch.
///
/// Deliberately one note, not a notes *app*. The thing a notch is good for is somewhere to put a
/// phone number for ninety seconds; anything with a list and a search field belongs in a window.
@MainActor
final class NotesDroplet: Droplet, ObservableObject {
    let id = "notes"
    let title = L("Scratch pad")
    let symbol = "note.text"
    let summary = L("One note, always where you left it. For the things that live for ninety seconds.")

    let enabled = Pref(key: "notes.enabled", path: \Settings.notesEnabled)

    var state = DropletState()

    @Published var text = "" {
        didSet { guard text != oldValue else { return }; scheduleSave() }
    }

    private var saveWork: DispatchWorkItem?

    private var fileURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)
            .first ?? URL(fileURLWithPath: NSTemporaryDirectory())
        return base.appendingPathComponent(App.bundleID, isDirectory: true)
            .appendingPathComponent("scratch.txt")
    }

    func attach(to context: DropletContext) { state.context = context }

    func start() {
        let url = fileURL
        Task.detached(priority: .utility) {
            guard let data = try? Data(contentsOf: url) else { return }
            let loaded = String(decoding: data, as: UTF8.self)
            await MainActor.run { [weak self] in
                // A note typed during the deferred load must not be thrown away.
                guard let self, self.text.isEmpty else { return }
                self.text = loaded
            }
        }
    }

    func stop() { save() }

    private func scheduleSave() {
        saveWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.save() }
        saveWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5, execute: work)
    }

    private func save() {
        let url = fileURL
        let snapshot = text
        Task.detached(priority: .utility) {
            try? FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(), withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700]
            )
            try? Data(snapshot.utf8).write(to: url, options: .atomic)
        }
    }
}
