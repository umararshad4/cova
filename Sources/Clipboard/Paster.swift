import AppKit
import ApplicationServices
import Carbon.HIToolbox

/// Puts an entry back on the pasteboard, and — only if the user opted in — presses ⌘V for them.
///
/// **The default is copy-only, and it is genuinely good rather than a consolation prize.** The
/// island lives in a `.nonactivatingPanel`, so clicking an entry never deactivated the user's app:
/// it is still frontmost, and ⌘V lands exactly where they expect.
///
/// Pressing ⌘V ourselves means posting a synthetic key event to `.cghidEventTap`, which macOS gates
/// on `kTCCServicePostEvent` — the Accessibility toggle. Without the grant `CGEvent.post` silently
/// does nothing: no error, no prompt, no clue. That contradicts the app's headline privacy claim,
/// so it cannot be the default.
@MainActor
enum Paster {
    /// Writes the entry and tells the store to expect its own change count back.
    static func copy(_ entry: ClipboardEntry, from store: ClipboardStore) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        switch entry.kind {
        case .image:
            if let data = store.data(for: entry) { pasteboard.setData(data, forType: .png) }
        case .richText:
            if let data = store.data(for: entry) { pasteboard.setData(data, forType: .rtf) }
            pasteboard.setString(entry.text, forType: .string)
        case .text, .link:
            pasteboard.setString(entry.text, forType: .string)
        }
        store.expect(changeCount: pasteboard.changeCount)
    }

    static var canPasteDirectly: Bool { AXIsProcessTrusted() }

    /// Asks for Accessibility. **Detached on purpose**: the prompt blocks, and this app has already
    /// been bitten once by a consent prompt occupying the main actor, which stalled every
    /// `Task { @MainActor }` in the process with no error anywhere.
    static func requestAccessibility() {
        Task.detached {
            let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true]
            _ = AXIsProcessTrustedWithOptions(options as CFDictionary)
        }
    }

    /// Copies, then optionally synthesises ⌘V. Returns whether it actually pasted.
    @discardableResult
    static func paste(_ entry: ClipboardEntry, from store: ClipboardStore, directly: Bool) -> Bool {
        copy(entry, from: store)
        guard directly, canPasteDirectly else { return false }
        // A beat, so the island has collapsed and focus has settled before the keystroke lands.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) {
            let source = CGEventSource(stateID: .combinedSessionState)
            let down = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: true)
            let up = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: false)
            down?.flags = .maskCommand
            up?.flags = .maskCommand
            down?.post(tap: .cghidEventTap)
            up?.post(tap: .cghidEventTap)
        }
        return true
    }
}
