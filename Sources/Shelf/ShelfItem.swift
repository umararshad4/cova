import AppKit
import UniformTypeIdentifiers

/// One thing parked on the shelf.
///
/// Identity is a **bookmark**, not a path. The app is not sandboxed, so a plain path would work for
/// access — but a bookmark also survives the file being renamed or moved within its volume, which
/// is exactly the thing a staging area has to survive. A shelf that forgets a file because the user
/// tidied their Desktop is worse than no shelf.
struct ShelfItem: Identifiable, Equatable {
    let id: UUID
    var bookmark: Data
    var displayName: String
    var typeIdentifier: String
    var byteSize: Int64
    var addedAt: Date
    /// Bundle id of whatever was frontmost when it arrived. Best-effort; used only for an icon.
    var sourceBundleID: String?
    var pinned: Bool
    /// True when the drop was text or an image with no file behind it, so we wrote one ourselves.
    /// Staged files are ours to delete when the item leaves the shelf; referenced files never are.
    var isStaged: Bool

    /// Resolved lazily and cached. Nil means the bookmark no longer points at anything reachable.
    var url: URL?
    /// Set when the bookmark resolved but the file has moved or the volume is offline.
    var isStale: Bool = false
    /// Filled in by `TextRecognizer` for images. Joins the search haystack.
    var ocrText: String?

    var type: UTType? { UTType(typeIdentifier) }
    var isImage: Bool { type?.conforms(to: .image) == true }

    var searchHaystack: String {
        [displayName, ocrText ?? ""].joined(separator: " ")
    }

    static func == (lhs: ShelfItem, rhs: ShelfItem) -> Bool {
        lhs.id == rhs.id
            && lhs.pinned == rhs.pinned
            && lhs.isStale == rhs.isStale
            && lhs.url == rhs.url
            && lhs.ocrText == rhs.ocrText
    }
}

/// The persisted form: bookmark and metadata, never the file's contents.
struct ShelfRecord: Codable {
    var id: UUID
    var bookmark: Data
    var displayName: String
    var typeIdentifier: String
    var byteSize: Int64
    var addedAt: Date
    var sourceBundleID: String?
    var pinned: Bool
    var isStaged: Bool
    var ocrText: String?

    init(_ item: ShelfItem) {
        id = item.id
        bookmark = item.bookmark
        displayName = item.displayName
        typeIdentifier = item.typeIdentifier
        byteSize = item.byteSize
        addedAt = item.addedAt
        sourceBundleID = item.sourceBundleID
        pinned = item.pinned
        isStaged = item.isStaged
        ocrText = item.ocrText
    }

    var item: ShelfItem {
        ShelfItem(
            id: id, bookmark: bookmark, displayName: displayName,
            typeIdentifier: typeIdentifier, byteSize: byteSize, addedAt: addedAt,
            sourceBundleID: sourceBundleID, pinned: pinned, isStaged: isStaged,
            url: nil, isStale: false, ocrText: ocrText
        )
    }
}

/// What a drag or a paste is carrying. Classified once, from the pasteboard's declared types.
enum ShelfPayload: Equatable {
    case files([URL])
    case image(Data, ext: String)
    case text(String)
    case url(URL)

    /// The types a drop target must register to receive any of these.
    static let acceptedTypes: [NSPasteboard.PasteboardType] = [
        .fileURL, .png, .tiff, .URL, .string, .rtf,
    ]

    /// Reads a pasteboard once and decides what it is. File URLs win — dragging a file out of
    /// Finder also puts its name on the pasteboard as a string, and staging that as a .txt instead
    /// of keeping the file is the obvious way to get this wrong.
    @MainActor
    static func read(_ pasteboard: NSPasteboard) -> ShelfPayload? {
        if let urls = pasteboard.readObjects(forClasses: [NSURL.self],
                                             options: [.urlReadingFileURLsOnly: true]) as? [URL],
           !urls.isEmpty {
            return .files(urls)
        }
        if let data = pasteboard.data(forType: .png) { return .image(data, ext: "png") }
        if let data = pasteboard.data(forType: .tiff) { return .image(data, ext: "tiff") }
        if let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: nil) as? [URL],
           let first = urls.first {
            return .url(first)
        }
        if let text = pasteboard.string(forType: .string), !text.isEmpty { return .text(text) }
        return nil
    }
}
