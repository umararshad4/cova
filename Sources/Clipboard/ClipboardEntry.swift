import AppKit
import CryptoKit
import SwiftUI

enum ClipboardKind: String, Codable {
    case text
    case richText
    case image
    case link

    var symbol: String {
        switch self {
        case .text: return "text.alignleft"
        case .richText: return "doc.richtext"
        case .image: return "photo"
        case .link: return "link"
        }
    }
}

/// One thing that was on the pasteboard.
struct ClipboardEntry: Identifiable, Codable, Equatable {
    var id: UUID
    var kind: ClipboardKind
    /// Inline for text and links; a preview line for the others.
    var text: String
    /// File name inside `Blobs/` for images and RTF. Nil for inline text.
    var blob: String?
    var sourceBundleID: String?
    var sourceAppName: String?
    var createdAt: Date
    var pinned: Bool
    /// Which user collection it belongs to. Nil is the default "Clipboard" collection.
    var collection: String?
    /// Filled in by Vision for images.
    var ocrText: String?
    var byteSize: Int
    /// SHA-256 of the content, so re-copying the same thing moves one entry instead of adding one.
    var contentHash: String
    /// True when the text was longer than the inline cap.
    var truncated: Bool

    var searchHaystack: String {
        [text, ocrText ?? "", sourceAppName ?? ""].joined(separator: " ")
    }

    var characterCount: Int { text.count }
    var lineCount: Int { text.isEmpty ? 0 : text.split(separator: "\n", omittingEmptySubsequences: false).count }

    static func hash(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}

/// A user-made grouping. Colour is derived from the name rather than stored, so renaming is the
/// only edit there is and there is no second thing to keep in sync.
enum ClipboardCollection {
    static let palette: [Color] = [.blue, .green, .orange, .pink, .purple, .teal, .yellow, .red]

    static func color(for name: String?) -> Color {
        guard let name, !name.isEmpty else { return .gray }
        var hash: UInt64 = 5381
        for byte in name.utf8 { hash = hash &* 33 &+ UInt64(byte) }
        return palette[Int(hash % UInt64(palette.count))]
    }
}
