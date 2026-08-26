import Foundation

/// One `ActivityService`, shared by the two droplets that read from it.
///
/// Focus and recording are separate features with separate toggles, but they are fed by a single
/// service — one Focus-assertions file watcher, one CoreAudio microphone listener, one camera poll.
/// Splitting them into two services would double all three; letting either one call `stop()`
/// directly would switch the other off. Hence a refcount: the service runs while at least one
/// droplet holds it.
///
/// ponytail: concrete rather than a generic `SharedService<T>`. There is exactly one shared service
/// in the app; a generic box for a single use is ceremony, not reuse.
@MainActor
final class ActivitySource {
    /// Fires with the active Focus mode, or nil when the last one turns off.
    var onFocus: ((String?, String) -> Void)?
    /// Fires when a microphone, camera or screen-recording stream opens or closes.
    var onRecording: ((RecordingKind, Bool) -> Void)?

    /// The ledger, split out so `--self-test` can drive it without starting a real file watcher.
    /// An off-by-one here is invisible until someone has both features on, turns one off, and
    /// silently loses the other — so it is worth the fifteen lines.
    struct Refcount {
        private var holders: Set<String> = []

        /// True when this retain is the one that should start the service.
        mutating func retain(_ id: String) -> Bool {
            holders.insert(id).inserted && holders.count == 1
        }

        /// True when this release is the one that should stop it.
        mutating func release(_ id: String) -> Bool {
            holders.remove(id) != nil && holders.isEmpty
        }

        var isHeld: Bool { !holders.isEmpty }
    }

    private let service = ActivityService()
    private var refcount = Refcount()

    init() {
        service.onFocus = { [weak self] name, symbol in self?.onFocus?(name, symbol) }
        service.onRecording = { [weak self] kind, active in self?.onRecording?(kind, active) }
    }

    /// Whoever holds it, keeps it running.
    func retain(_ id: String) {
        guard refcount.retain(id) else { return }
        Debug.log("activity source: starting for \(id)")
        service.start()
    }

    func release(_ id: String) {
        guard refcount.release(id) else { return }
        Debug.log("activity source: stopping, last holder was \(id)")
        service.stop()
    }

    /// Camera and screen-recording detection is a poll; the microphone and Focus are not. Only the
    /// recording droplet has any use for it, so only the recording droplet drives it.
    func setPollingEnabled(_ enabled: Bool) {
        guard refcount.isHeld else { return }
        service.setPollingEnabled(enabled)
    }

    var isRunning: Bool { refcount.isHeld }
}
