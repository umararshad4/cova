import AppKit
import UniformTypeIdentifiers

/// Everything on the shelf, shared by every island.
///
/// One store, N views. Geometry, hover and expansion are genuinely per-display — which is why each
/// island has its own coordinator — but the shelf's *contents* are not: dropping a file on the
/// external monitor's notch and dragging it out of the laptop's is the expected behaviour, not a
/// bug. `IslandCoordinator` takes one by injection so the self-test and the render harness can pass
/// a scratch store instead of the user's real shelf.
@MainActor
final class ShelfStore: ObservableObject {
    static let shared = ShelfStore()

    @Published private(set) var items: [ShelfItem] = []
    /// Published separately so the coordinator can observe *only* the count. Republishing the whole
    /// store would fire `NotchPanel`'s size observer once per thumbnail load.
    @Published private(set) var itemCount = 0
    @Published var selection: Set<UUID> = []

    /// Capacity, pushed in from settings. Pins never count against it.
    var maxItems = 50
    /// Whether dragging an item into another app also takes it off the shelf. Off by default: the
    /// shelf is a staging area, and a file you drag somewhere twice is the common case.
    var removeOnDragOut = false

    private let directory: URL
    private var saveWork: DispatchWorkItem?
    private var didLoad = false

    /// Does **no** I/O. `--self-test` builds one per case and must not touch the user's shelf, and
    /// `IslandCoordinator` is constructed long before the deferred `load()` is allowed to run.
    init(directory: URL? = nil) {
        self.directory = directory ?? Self.defaultDirectory
    }

    static var defaultDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)
            .first ?? URL(fileURLWithPath: NSTemporaryDirectory())
        return base.appendingPathComponent(App.bundleID, isDirectory: true)
            .appendingPathComponent("Shelf", isDirectory: true)
    }

    var indexURL: URL { directory.appendingPathComponent("index.json") }
    var stagingDirectory: URL { directory.appendingPathComponent("Staging", isDirectory: true) }

    /// Staged files must never escape the app's own container — asserted in `--self-test`, because
    /// this is the one path in the shelf that writes rather than references.
    static func stagingURL(base: URL, id: UUID, ext: String) -> URL {
        base.appendingPathComponent("Staging", isDirectory: true)
            .appendingPathComponent(id.uuidString)
            .appendingPathExtension(ext)
    }

    // MARK: - Adding

    @discardableResult
    func add(payload: ShelfPayload, from bundleID: String? = nil) -> Int {
        let source = bundleID ?? NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        switch payload {
        case .files(let urls):
            let added = urls.compactMap { reference($0, source: source) }
            insert(added)
            return added.count
        case .image(let data, let ext):
            guard let item = stage(data, ext: ext, name: "Image", source: source) else { return 0 }
            insert([item])
            return 1
        case .text(let text):
            guard let data = text.data(using: .utf8),
                  let item = stage(data, ext: "txt", name: Self.title(for: text), source: source)
            else { return 0 }
            insert([item])
            return 1
        case .url(let url):
            let line = url.absoluteString
            guard let data = line.data(using: .utf8),
                  let item = stage(data, ext: "txt", name: url.host ?? "Link", source: source)
            else { return 0 }
            insert([item])
            return 1
        }
    }

    @discardableResult
    func add(pasteboard: NSPasteboard, from bundleID: String? = nil) -> Int {
        guard let payload = ShelfPayload.read(pasteboard) else { return 0 }
        return add(payload: payload, from: bundleID)
    }

    /// First line, trimmed — a shelf full of items called "Text" is useless.
    static func title(for text: String) -> String {
        let line = text.split(separator: "\n", maxSplits: 1).first.map(String.init) ?? "Text"
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty { return "Text" }
        return trimmed.count > 40 ? String(trimmed.prefix(40)) + "…" : trimmed
    }

    private func reference(_ url: URL, source: String?) -> ShelfItem? {
        guard let bookmark = try? url.bookmarkData() else {
            Debug.log("shelf: could not bookmark \(url.lastPathComponent)")
            return nil
        }
        let values = try? url.resourceValues(forKeys: [.fileSizeKey, .contentTypeKey])
        return ShelfItem(
            id: UUID(),
            bookmark: bookmark,
            displayName: url.lastPathComponent,
            typeIdentifier: values?.contentType?.identifier ?? UTType.data.identifier,
            byteSize: Int64(values?.fileSize ?? 0),
            addedAt: Date(),
            sourceBundleID: source,
            pinned: false,
            isStaged: false,
            url: url
        )
    }

    private func stage(_ data: Data, ext: String, name: String, source: String?) -> ShelfItem? {
        let id = UUID()
        let target = Self.stagingURL(base: directory, id: id, ext: ext)
        do {
            try FileManager.default.createDirectory(
                at: stagingDirectory, withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700]
            )
            try data.write(to: target, options: .atomic)
        } catch {
            Debug.log("shelf: staging failed — \(error.localizedDescription)")
            return nil
        }
        guard let bookmark = try? target.bookmarkData() else { return nil }
        return ShelfItem(
            id: id,
            bookmark: bookmark,
            displayName: ext == "txt" ? name : "\(name).\(ext)",
            typeIdentifier: UTType(filenameExtension: ext)?.identifier ?? UTType.data.identifier,
            byteSize: Int64(data.count),
            addedAt: Date(),
            sourceBundleID: source,
            pinned: false,
            isStaged: true,
            url: target
        )
    }

    private func insert(_ new: [ShelfItem]) {
        guard !new.isEmpty else { return }
        items.insert(contentsOf: new, at: 0)
        let (kept, dropped) = Self.trim(items, max: maxItems)
        items = kept
        for item in dropped { discardStagedFile(item) }
        publish()
    }

    // MARK: - Mutating

    func remove(ids: Set<UUID>) {
        let going = items.filter { ids.contains($0.id) }
        items.removeAll { ids.contains($0.id) }
        selection.subtract(ids)
        for item in going { discardStagedFile(item) }
        publish()
    }

    func clear() {
        let going = items.filter { !$0.pinned }
        items.removeAll { !$0.pinned }
        selection.removeAll()
        for item in going { discardStagedFile(item) }
        publish()
    }

    func togglePin(_ id: UUID) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        items[index].pinned.toggle()
        publish()
    }

    func setOCR(_ text: String, for id: UUID) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        items[index].ocrText = text
        publish()
    }

    /// Only a file *we* wrote is ours to delete. Removing a referenced file from the shelf must
    /// never delete the user's actual document — the shelf is a staging area, not a trash can.
    private func discardStagedFile(_ item: ShelfItem) {
        guard item.isStaged, let url = item.url else { return }
        try? FileManager.default.removeItem(at: url)
    }

    private func publish() {
        itemCount = items.count
        scheduleSave()
    }

    // MARK: - Capacity

    /// Oldest-first eviction, and a pin is exempt. Returns what to keep and what to discard, so the
    /// caller can delete the staged files of the ones going.
    static func trim(_ items: [ShelfItem], max: Int) -> (kept: [ShelfItem], dropped: [ShelfItem]) {
        var keptUnpinned = 0
        var kept: [ShelfItem] = []
        var dropped: [ShelfItem] = []
        // `items` is newest-first, so walking forwards keeps the newest and drops the tail.
        for item in items {
            if item.pinned {
                kept.append(item)
            } else if keptUnpinned < max {
                kept.append(item)
                keptUnpinned += 1
            } else {
                dropped.append(item)
            }
        }
        return (kept, dropped)
    }

    // MARK: - Persistence

    /// Bookmark resolution can hit TCC and an unmounted volume, so this is deferred at launch and
    /// runs off the main actor. `[.withoutUI, .withoutMounting]` are both mandatory: without them a
    /// bookmark pointing at an offline network volume blocks whatever resolves it.
    nonisolated static func resolve(_ record: ShelfRecord) -> (url: URL?, stale: Bool) {
        var stale = false
        let url = try? URL(
            resolvingBookmarkData: record.bookmark,
            options: [.withoutUI, .withoutMounting],
            relativeTo: nil,
            bookmarkDataIsStale: &stale
        )
        guard let url, FileManager.default.fileExists(atPath: url.path) else {
            return (url, true)
        }
        return (url, stale)
    }

    func load() {
        guard !didLoad else { return }
        didLoad = true
        let indexURL = self.indexURL
        Task.detached(priority: .utility) {
            guard let data = try? Data(contentsOf: indexURL),
                  let records = try? JSONDecoder().decode([ShelfRecord].self, from: data)
            else { return }
            let resolved: [ShelfItem] = records.map { record in
                var item = record.item
                let (url, stale) = ShelfStore.resolve(record)
                item.url = url
                item.isStale = stale
                return item
            }
            await MainActor.run { [weak self] in
                guard let self else { return }
                // A drop that landed during the deferred load must not be thrown away.
                let existing = Set(self.items.map(\.id))
                self.items.append(contentsOf: resolved.filter { !existing.contains($0.id) })
                self.itemCount = self.items.count
                self.collectGarbage()
            }
        }
    }

    /// Anything in Staging/ that no item references is ours and unreachable — a crash between
    /// writing the file and saving the index, or a delete that never got persisted.
    private func collectGarbage() {
        let referenced = Set(items.compactMap { $0.isStaged ? $0.url?.lastPathComponent : nil })
        let staging = stagingDirectory
        Task.detached(priority: .background) {
            guard let names = try? FileManager.default.contentsOfDirectory(atPath: staging.path)
            else { return }
            for name in names where !referenced.contains(name) {
                try? FileManager.default.removeItem(at: staging.appendingPathComponent(name))
            }
        }
    }

    private func scheduleSave() {
        saveWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.save() }
        saveWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5, execute: work)
    }

    func save() {
        let records = items.map(ShelfRecord.init)
        let directory = self.directory
        let indexURL = self.indexURL
        Task.detached(priority: .utility) {
            guard let data = try? JSONEncoder().encode(records) else { return }
            try? FileManager.default.createDirectory(
                at: directory, withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700]
            )
            try? data.write(to: indexURL, options: .atomic)
        }
    }

    // MARK: - Demo

    /// Seeds the render harness. Never touches disk.
    static func demo() -> ShelfStore {
        let store = ShelfStore(directory: URL(fileURLWithPath: NSTemporaryDirectory()))
        store.items = [
            ShelfItem(id: UUID(), bookmark: Data(), displayName: "Invoice.pdf",
                      typeIdentifier: UTType.pdf.identifier, byteSize: 184_320, addedAt: Date(),
                      sourceBundleID: nil, pinned: true, isStaged: false, url: nil),
            ShelfItem(id: UUID(), bookmark: Data(), displayName: "Vakantie.jpg",
                      typeIdentifier: UTType.jpeg.identifier, byteSize: 2_411_000, addedAt: Date(),
                      sourceBundleID: nil, pinned: false, isStaged: false, url: nil),
            ShelfItem(id: UUID(), bookmark: Data(), displayName: "Archive.zip",
                      typeIdentifier: UTType.zip.identifier, byteSize: 51_200_000, addedAt: Date(),
                      sourceBundleID: nil, pinned: false, isStaged: false, url: nil),
        ]
        store.itemCount = store.items.count
        return store
    }

    /// `--self-test` needs a populated store without touching disk or the real shelf.
    func seedForTesting(_ count: Int) {
        items = (0..<count).map { index in
            ShelfItem(id: UUID(), bookmark: Data(), displayName: "file\(index)",
                      typeIdentifier: UTType.data.identifier, byteSize: 0, addedAt: Date(),
                      sourceBundleID: nil, pinned: false, isStaged: false, url: nil)
        }
        itemCount = count
    }
}
