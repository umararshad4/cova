import AppKit

/// What every droplet is handed, once, at attach time.
///
/// Constructor injection is not available: `DropletRegistry.all` is a `static let`, so the
/// instances exist before `AppDelegate` does. A context also means the next shared dependency is
/// one field here rather than an edit to twenty initialisers.
@MainActor
final class DropletContext {
    let islands: IslandGroup
    let settings: Settings
    let license: License
    let flags: FeatureFlags
    let sound: SoundService

    /// Whether the island is visible and continuous effects may run.
    var effectsActive = true
    /// True under `--self-test`: bookkeeping runs, `start()`/`stop()` do not. Without this the
    /// suite would spawn a Bluetooth thread and trip a TCC prompt on a CI runner.
    var dryRun = false

    init(islands: IslandGroup,
         settings: Settings,
         license: License,
         flags: FeatureFlags,
         sound: SoundService) {
        self.islands = islands
        self.settings = settings
        self.license = license
        self.flags = flags
        self.sound = sound
    }

    /// A context for UI that only asks questions. `wants` and `blockedReason` read the settings,
    /// the licence and the flags and nothing else — and the settings window has no business
    /// reaching the real islands, so it gets an empty group rather than the app's.
    @MainActor static let inspector = DropletContext(
        islands: IslandGroup(), settings: .shared, license: .shared,
        flags: .shared, sound: SoundService()
    )

    /// Tell every droplet the island's presentation may have changed. Called by `AppDelegate` on
    /// visibility and expansion changes, and by `MediaDroplet` when playback starts or stops.
    func presentationChanged() { DropletRegistry.presentationDidChange() }

    /// Diagnostic hook, driven by `defaults write <bundle-id> debugSkipServices "a,b"`.
    /// Env vars do not survive LaunchServices, so this has to come from defaults.
    static let skipped: Set<String> = Set(
        (UserDefaults.standard.string(forKey: "debugSkipServices") ?? "")
            .split(separator: ",").map { String($0).trimmingCharacters(in: .whitespaces) }
    )

    /// Every axis that can switch a droplet off, in one predicate.
    ///
    /// Gating happens here — at the point a service is *started* — and never in a view. A view with
    /// no coordinator field renders nothing already, so not starting the service is sufficient, and
    /// it means there is exactly one place to audit when the paywall goes live.
    func wants(_ droplet: any Droplet, depth: Int = 0) -> Bool {
        // A `dependsOn` cycle is a programming error, caught by `--self-test`. The cap is here so
        // that a cycle which somehow ships hangs nothing at launch.
        guard depth < 8 else { return false }
        guard settings[keyPath: droplet.enabled.path] else { return false }
        if Self.skipped.contains(droplet.id) { return false }
        if let alias = droplet.legacySkipToken, Self.skipped.contains(alias) { return false }
        if droplet.isPro, !license.isPro { return false }
        if let feature = droplet.killSwitch, !flags.isEnabled(feature) { return false }
        if let parent = droplet.dependsOn, !wants(parent, depth: depth + 1) { return false }
        return true
    }

    /// Why a droplet the user switched *on* is not running. Shown in its settings pane, because
    /// "the toggle is green and nothing happens" is the worst possible answer.
    func blockedReason(_ droplet: any Droplet) -> String? {
        guard settings[keyPath: droplet.enabled.path] else { return nil }
        if Self.skipped.contains(droplet.id) || droplet.legacySkipToken.map(Self.skipped.contains) == true {
            return "Disabled by the debugSkipServices diagnostic key."
        }
        if droplet.isPro, !license.isPro { return "Included in Tyland Pro." }
        if let feature = droplet.killSwitch, !flags.isEnabled(feature) {
            return "Temporarily switched off — a macOS update broke it. It will return in an update."
        }
        if let parent = droplet.dependsOn, !wants(parent) { return "Needs \(parent.title) to be on." }
        return nil
    }
}
