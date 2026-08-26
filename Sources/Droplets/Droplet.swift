import SwiftUI

/// One preference addressed two ways at once: the historic key string that is already on users'
/// disks, and the key path that makes a rename a compile error.
///
/// Key names are load-bearing — a droplet may not derive its enable key from its `id`, because the
/// ten that shipped before droplets existed are named things like `showNowPlaying`. `--self-test`
/// writes through the path and reads the raw string back, so the two cannot silently drift apart.
struct Pref<Value: DefaultsValue> {
    let key: String
    let path: ReferenceWritableKeyPath<Settings, Value>

    init(key: String, path: ReferenceWritableKeyPath<Settings, Value>) {
        self.key = key
        self.path = path
    }
}

/// Bookkeeping every droplet gets for free — one stored line per conformer.
@MainActor
struct DropletState {
    var isRunning = false
    /// Set once, by `attach(to:)`, before anything can run. Force-unwrapped on read for the same
    /// reason `IslandGroup.primary` is: a droplet reached before attachment is a wiring bug, and a
    /// silent `nil` would turn it into a feature that mysteriously does nothing.
    var context: DropletContext!
}

/// One self-contained feature: its service, the island slots it owns, its preferences, its
/// permissions, its pro gate and its kill switch — declared in one file, registered in one list.
///
/// Before this, a feature cost nine hand-edits spread over four files, and the failure mode was not
/// hypothetical: `Permission.neededBy` was a second list that had to be kept in step with the
/// first, and onboarding asked for every permission whether or not anything used it.
@MainActor
protocol Droplet: AnyObject {
    /// Stable forever. Also the `Debug.log` name, the `debugSkipServices` token, the settings-row
    /// identity, and the prefix of every *new* preference key this droplet adds.
    var id: String { get }
    var title: String { get }
    var symbol: String { get }
    var summary: String { get }

    /// The single preference that switches the whole droplet on.
    var enabled: Pref<Bool> { get }

    var isPro: Bool { get }
    var killSwitch: FeatureFlags.Feature? { get }
    var requiredPermissions: [Permission] { get }
    /// Off whenever that droplet is off. Routes needs calendar; the waveform needs Now Playing.
    var dependsOn: (any Droplet)? { get }
    /// Island slots this droplet owns. Withdrawn on stop, so a live card cannot outlive its source.
    var slots: [String] { get }
    /// Deferred start, for services whose first call blocks on a consent prompt.
    var startDelay: Duration? { get }
    /// True for the handful whose lifecycle is a state machine rather than a boolean. They are
    /// still listed, gated and asked about in onboarding; only the reconcile loop skips them.
    var managesOwnLifecycle: Bool { get }
    /// Preserves a documented `debugSkipServices` token across an id split.
    var legacySkipToken: String? { get }

    var state: DropletState { get set }

    /// Injected once, before anything runs. Callbacks are wired here, not in `start()`, so that
    /// starting and stopping repeatedly does not stack duplicate handlers.
    func attach(to context: DropletContext)
    func start()
    func stop()
    /// Push every preference this droplet owns into whatever holds it. Called on every change.
    func apply(_ settings: Settings)
    /// The island's visibility or expansion changed. The audio tap is gated on this rather than on
    /// playback, because a hidden island must not keep a CoreAudio process tap alive.
    func presentationDidChange()
}

extension Droplet {
    var isPro: Bool { false }
    var killSwitch: FeatureFlags.Feature? { nil }
    var requiredPermissions: [Permission] { [] }
    var dependsOn: (any Droplet)? { nil }
    var slots: [String] { [] }
    var startDelay: Duration? { nil }
    var managesOwnLifecycle: Bool { false }
    var legacySkipToken: String? { nil }

    var ctx: DropletContext { state.context }
    var isRunning: Bool { state.isRunning }

    func attach(to context: DropletContext) { state.context = context }
    func apply(_ settings: Settings) {}
    func presentationDidChange() {}

    /// Idempotent by construction, honours `startDelay`, and withdraws every declared slot on the
    /// way down. This is the one copy of what used to be pasted into every `setRunning` call site.
    func setRunning(_ wanted: Bool) {
        guard wanted != state.isRunning else { return }
        state.isRunning = wanted
        if wanted {
            Debug.log("starting \(id)")
            guard !ctx.dryRun else { return }
            guard let delay = startDelay else { return start() }
            // Deferred, and re-checked on arrival: the widget may have been switched off again
            // while we slept.
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: delay)
                guard let self, self.state.isRunning else { return }
                self.start()
            }
        } else {
            Debug.log("stopping \(id)")
            if !ctx.dryRun { stop() }
            for slot in slots { ctx.islands.withdraw(slot: slot) }
        }
    }
}
