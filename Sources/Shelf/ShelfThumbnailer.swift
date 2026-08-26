import AppKit
import QuickLookThumbnailing

/// Thumbnails for shelf items, off the main actor.
///
/// QuickLook generation opens and renders the file, which for a large PDF or video is tens to
/// hundreds of milliseconds — and it can block on a TCC prompt the first time a folder is touched.
/// Neither belongs on the main actor: the app has already been bitten once by a consent prompt
/// occupying it, which stalled every `Task { @MainActor }` in the process with no error anywhere.
final class ShelfThumbnailer: @unchecked Sendable {
    static let shared = ShelfThumbnailer()

    private let queue = DispatchQueue(label: App.queue("thumbnails"), qos: .utility)
    private let cache = NSCache<NSUUID, NSImage>()
    private var inFlight = Set<UUID>()
    private let lock = NSLock()

    private init() { cache.countLimit = 120 }

    static let size = CGSize(width: 64, height: 64)

    func cached(_ id: UUID) -> NSImage? { cache.object(forKey: id as NSUUID) }

    /// Generates once per item and calls back on the main actor. Repeated calls while one is in
    /// flight are dropped rather than queued — a scrolling list asks for the same thumbnail on
    /// every body pass.
    func thumbnail(for id: UUID, url: URL, scale: CGFloat, completion: @escaping @MainActor (NSImage) -> Void) {
        if let hit = cached(id) {
            Task { @MainActor in completion(hit) }
            return
        }
        lock.lock()
        let alreadyRunning = !inFlight.insert(id).inserted
        lock.unlock()
        guard !alreadyRunning else { return }

        queue.async { [weak self] in
            guard let self else { return }
            let request = QLThumbnailGenerator.Request(
                fileAt: url, size: Self.size, scale: scale,
                representationTypes: .thumbnail
            )
            QLThumbnailGenerator.shared.generateBestRepresentation(for: request) { rep, _ in
                // Falls back to the file's Finder icon, which always exists and is honest about
                // what the file is. An empty tile would just look broken.
                let image = rep.map { NSImage(cgImage: $0.cgImage, size: Self.size) }
                    ?? NSWorkspace.shared.icon(forFile: url.path)
                self.cache.setObject(image, forKey: id as NSUUID)
                self.lock.lock()
                self.inFlight.remove(id)
                self.lock.unlock()
                Task { @MainActor in completion(image) }
            }
        }
    }
}
