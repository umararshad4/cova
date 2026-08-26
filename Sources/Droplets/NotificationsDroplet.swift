import AppKit
import ApplicationServices

/// Recent notifications, read out of Notification Center's own UI.
///
/// **There is no sanctioned API for this, and this file should be read before it is trusted.**
/// Two routes exist and both are compromises:
///
/// 1. The notification store at `~/Library/Group Containers/group.com.apple.usernoted/db2/db`.
///    Historically the more stable of the two, but on current macOS it is behind Full Disk Access —
///    a far larger ask than anything else in this app, for one widget.
/// 2. Reading Notification Center's accessibility tree, which is what this does. It needs the
///    Accessibility grant the window snapper already asks for, and it breaks whenever Apple
///    rearranges that view.
///
/// So: it degrades to "unavailable" rather than to an empty list (an empty list would look like
/// "you have no notifications", which is a lie), it carries a `FeatureFlags` kill switch so a macOS
/// point release that breaks it can be switched off without shipping a build, and it only reads
/// while its pane is actually on screen — walking an AX tree is not something to do on a timer.
@MainActor
final class NotificationsDroplet: Droplet, ObservableObject {
    let id = "notifications"
    let title = L("Notifications")
    let symbol = "bell.badge"
    let summary = L("Recent notifications, kept in the shelf. Experimental — no supported API exists.")

    let enabled = Pref(key: "notifications.enabled", path: \Settings.notificationsEnabled)
    let killSwitch: FeatureFlags.Feature? = .notifications
    let requiredPermissions: [Permission] = [.accessibility]

    var state = DropletState()

    struct Item: Identifiable, Equatable {
        let id: String
        var app: String
        var title: String
        var body: String
    }

    enum Availability: Equatable {
        case unknown
        case ready
        /// Accessibility is not granted.
        case needsAccessibility
        /// Granted, but nothing recognisable was found — macOS moved the furniture.
        case unsupported
    }

    @Published private(set) var items: [Item] = []
    @Published private(set) var availability: Availability = .unknown

    private var token: Heartbeat.Token?
    /// Only true while the notifications pane is actually visible.
    private var watching = false

    func attach(to context: DropletContext) { state.context = context }

    func start() { refresh() }

    func stop() {
        setWatching(false)
        items = []
        availability = .unknown
    }

    /// Driven by the pane appearing and disappearing.
    func setWatching(_ value: Bool) {
        guard value != watching else { return }
        watching = value
        if value {
            refresh()
            token = Heartbeat.shared.subscribe(.slow) { [weak self] in self?.refresh() }
        } else {
            if let token { Heartbeat.shared.cancel(token) }
            token = nil
        }
    }

    func refresh() {
        guard AXIsProcessTrusted() else {
            availability = .needsAccessibility
            items = []
            return
        }
        let scraped = Self.scrape()
        // No notifications and a broken scrape look identical from here, so the difference is
        // whether we found the *container* — not whether it had anything in it.
        switch scraped {
        case .none:
            availability = .unsupported
            items = []
        case .some(let found):
            availability = .ready
            guard found != items else { return }
            items = found
        }
    }

    func requestAccess() { WindowManager.requestAccess() }

    // MARK: - Scraping

    private static let bundleID = "com.apple.notificationcenterui"

    /// Returns nil when Notification Center could not be read at all, and an array (possibly
    /// empty) when it could. That distinction is the whole reason this returns an optional.
    static func scrape() -> [Item]? {
        guard let app = NSRunningApplication
            .runningApplications(withBundleIdentifier: bundleID).first
        else { return nil }

        let element = AXUIElementCreateApplication(app.processIdentifier)
        guard let windows = children(of: element, attribute: kAXWindowsAttribute), !windows.isEmpty
        else { return nil }

        var found: [Item] = []
        for window in windows {
            collect(from: window, into: &found, depth: 0)
        }
        return found
    }

    /// Bounded walk. Notification Center's tree is shallow, and an unbounded one against an app we
    /// do not control is how a widget ends up spinning on somebody else's Mac.
    private static let maxDepth = 12
    private static let maxItems = 8

    private static func collect(from element: AXUIElement, into found: inout [Item], depth: Int) {
        guard depth < maxDepth, found.count < maxItems else { return }

        if let role = string(element, kAXRoleAttribute),
           role == kAXGroupRole || role == "AXCell",
           let item = item(from: element) {
            found.append(item)
            return
        }
        guard let kids = children(of: element, attribute: kAXChildrenAttribute) else { return }
        for child in kids { collect(from: child, into: &found, depth: depth + 1) }
    }

    /// A notification group has a title and at least one line of text under it. Anything without
    /// both is chrome, not a notification.
    private static func item(from element: AXUIElement) -> Item? {
        var texts: [String] = []
        gatherText(element, into: &texts, depth: 0)
        guard texts.count >= 2 else { return nil }
        let app = string(element, kAXDescriptionAttribute) ?? texts[0]
        return Item(
            id: texts.joined(separator: "|"),
            app: app,
            title: texts[0],
            body: texts.dropFirst().joined(separator: " ")
        )
    }

    private static func gatherText(_ element: AXUIElement, into texts: inout [String], depth: Int) {
        guard depth < 5, texts.count < 4 else { return }
        if let value = string(element, kAXValueAttribute), !value.isEmpty {
            texts.append(value)
        } else if let title = string(element, kAXTitleAttribute), !title.isEmpty {
            texts.append(title)
        }
        guard let kids = children(of: element, attribute: kAXChildrenAttribute) else { return }
        for child in kids { gatherText(child, into: &texts, depth: depth + 1) }
    }

    private static func children(of element: AXUIElement, attribute: String) -> [AXUIElement]? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success,
              let array = value as? [AXUIElement]
        else { return nil }
        return array
    }

    private static func string(_ element: AXUIElement, _ attribute: String) -> String? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success
        else { return nil }
        return value as? String
    }
}
