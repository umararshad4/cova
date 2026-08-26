import Foundation

/// In-progress downloads, with a chime when the last one finishes.
///
/// The first conformer, chosen because it exercises every part of the protocol at once: a deferred
/// start, an owned slot, a permission, a Pro sub-feature, and three preferences.
@MainActor
final class DownloadsDroplet: Droplet {
    let id = "downloads"
    let title = L("Downloads")
    let symbol = "arrow.down.circle"
    let summary = L("Shows download progress in the island, and chimes when the last one lands.")

    let enabled = Pref(key: "showDownloads", path: \Settings.showDownloads)
    let requiredPermissions: [Permission] = [.downloads]
    let slots = ["download"]
    /// The first read of ~/Downloads blocks on its own consent prompt, and nothing else should wait.
    let startDelay: Duration? = .milliseconds(300)

    var state = DropletState()

    private let service = DownloadsService()

    func attach(to context: DropletContext) {
        state.context = context

        service.onProgress = { [weak self] progress in
            guard let self else { return }
            self.ctx.islands.each { $0.download = progress.count > 0 ? progress : nil }
            if progress.count > 0 {
                self.ctx.islands.push(.download(progress))
            } else {
                self.ctx.islands.withdraw(slot: "download")
            }
        }
        service.onComplete = { [weak self] in
            self?.ctx.sound.play(.downloadComplete)
        }
    }

    func apply(_ settings: Settings) {
        service.readBrowserTotals = settings.readBrowserDownloadTotals
        // ~/Downloads is always watched; extra folders are Pro.
        service.folders = ctx.license.isPro
            ? settings.downloadFolders.map { URL(fileURLWithPath: $0) }
            : []
    }

    func start() { service.start() }

    func stop() {
        service.stop()
        // Slot withdrawal is automatic; nilling the published field is not, and a stale progress
        // ring would otherwise sit in the island forever.
        ctx.islands.each { $0.download = nil }
    }
}
