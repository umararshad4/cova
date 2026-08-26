import AppKit

/// A compact emoji picker, and a recents list.
///
/// The catalogue is built from Unicode blocks rather than a hand-written table of names. macOS
/// exposes no public API to enumerate emoji with their names, so a searchable one would mean
/// shipping and maintaining a few thousand hand-typed strings — plenty of scope for a typo nobody
/// ever notices. Browsing by category is honest about what is actually available, and the system
/// palette is one click away for anything else.
@MainActor
final class EmojiDroplet: Droplet, ObservableObject {
    let id = "emoji"
    let title = L("Emoji")
    let symbol = "face.smiling"
    let summary = L("Pick an emoji without leaving what you are doing. Recents come first.")

    let enabled = Pref(key: "emoji.enabled", path: \Settings.emojiEnabled)

    var state = DropletState()

    struct Category: Identifiable {
        let id: String
        let symbol: String
        let ranges: [ClosedRange<UInt32>]

        var emoji: [String] {
            ranges.flatMap { range in
                range.compactMap { scalar in
                    guard let unicode = Unicode.Scalar(scalar), unicode.properties.isEmoji,
                          unicode.properties.isEmojiPresentation
                    else { return nil }
                    return String(Character(unicode))
                }
            }
        }
    }

    static let categories: [Category] = [
        Category(id: "Smileys", symbol: "face.smiling",
                 ranges: [0x1F600...0x1F64F, 0x1F910...0x1F92F]),
        Category(id: "Gestures", symbol: "hand.wave",
                 ranges: [0x1F440...0x1F450, 0x1F918...0x1F91F]),
        Category(id: "Animals", symbol: "pawprint",
                 ranges: [0x1F400...0x1F43F, 0x1F980...0x1F9AE]),
        Category(id: "Food", symbol: "fork.knife",
                 ranges: [0x1F345...0x1F37F, 0x1F950...0x1F96F]),
        Category(id: "Objects", symbol: "lightbulb",
                 ranges: [0x1F4A0...0x1F4FF, 0x1F5A5...0x1F5FA]),
        Category(id: "Symbols", symbol: "heart",
                 ranges: [0x1F300...0x1F320, 0x2764...0x2764, 0x1F493...0x1F49F]),
    ]

    @Published private(set) var recents: [String] = []

    func attach(to context: DropletContext) { state.context = context }

    func apply(_ settings: Settings) {
        recents = settings.emojiRecents
    }

    func start() {}
    func stop() {}

    /// Copies rather than types it: typing needs Accessibility, and this app asks for it in exactly
    /// one opt-in place. Same trade as the clipboard, and the same reason it is fine — the island
    /// never took focus, so ⌘V lands where you were.
    func pick(_ emoji: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(emoji, forType: .string)
        ClipboardStore.shared.expect(changeCount: NSPasteboard.general.changeCount)

        var next = [emoji] + ctx.settings.emojiRecents.filter { $0 != emoji }
        if next.count > 24 { next = Array(next.prefix(24)) }
        ctx.settings.emojiRecents = next
        recents = next
    }

    /// The system palette, for everything the block ranges above do not cover.
    func openSystemPalette() {
        NSApp.orderFrontCharacterPalette(nil)
    }
}
