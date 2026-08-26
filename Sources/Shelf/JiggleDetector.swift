import CoreGraphics
import Foundation

/// Decides whether the pointer is being shaken.
///
/// A pure value type with no AppKit in it, so `--self-test` can drive it with synthetic point
/// streams. That matters more than usual here: the failure modes are a basket that never appears
/// (untestable by staring at it) and a basket that appears while you are scrubbing a video.
struct JiggleDetector {
    /// One slider, four constants. A four-knob panel is unusable, and four preferences is four more
    /// things `check-settings.sh` has to keep alive.
    struct Tuning: Equatable {
        var requiredReversals: Int
        var window: TimeInterval
        /// Samples shorter than this are pointer noise, not motion.
        var minSegment: CGFloat
        /// How far a leg must travel before its end counts as a reversal.
        var minTravel: CGFloat
        /// A slow, deliberate back-and-forth is not a shake.
        var minSpeed: CGFloat
        var cooldown: TimeInterval

        init(sensitivity: Double) {
            let t = min(max(sensitivity, 0), 1)
            requiredReversals = Int((4 - 2 * t).rounded())
            window = 0.45 + 0.35 * t
            minSegment = 10 - 5 * t
            minTravel = 18 - 9 * t
            minSpeed = 220 - 80 * t
            cooldown = 1.2
        }
    }

    private enum Axis { case horizontal, vertical }

    var tuning: Tuning

    private var last: (point: CGPoint, time: TimeInterval)?
    private var lastAxis: Axis?
    private var lastSign: CGFloat = 0
    private var travelSinceReversal: CGFloat = 0
    private var reversals: [TimeInterval] = []
    private var lastFired: TimeInterval = -.greatestFiniteMagnitude

    init(sensitivity: Double) { tuning = Tuning(sensitivity: sensitivity) }

    mutating func reset() {
        last = nil
        lastAxis = nil
        lastSign = 0
        travelSinceReversal = 0
        reversals.removeAll()
    }

    /// Returns true on the sample that completes a shake. Fires once per shake, not once per
    /// reversal — otherwise the basket strobes.
    mutating func accept(point: CGPoint, at time: TimeInterval) -> Bool {
        defer { last = (point, time) }
        guard let previous = last else { return false }

        let dx = point.x - previous.point.x
        let dy = point.y - previous.point.y
        let distance = hypot(dx, dy)
        let elapsed = time - previous.time
        guard elapsed > 0 else { return false }

        // Noise gate, then speed floor. Together these are what separate a shake from a careful
        // drag along a straight line and from trackpad jitter at the end of a flick.
        guard distance >= tuning.minSegment else { return false }
        guard distance / CGFloat(elapsed) >= tuning.minSpeed else { return false }

        let axis: Axis = abs(dx) >= abs(dy) ? .horizontal : .vertical
        let sign: CGFloat = (axis == .horizontal ? dx : dy) < 0 ? -1 : 1

        // Axis locking is what rejects a circular stir: a stir changes axis constantly and so never
        // accumulates two reversals on the same one.
        if axis == lastAxis, sign != lastSign, travelSinceReversal >= tuning.minTravel {
            reversals.append(time)
            travelSinceReversal = 0
        } else {
            travelSinceReversal += distance
        }
        lastAxis = axis
        lastSign = sign

        reversals.removeAll { time - $0 > tuning.window }
        guard reversals.count >= tuning.requiredReversals,
              time - lastFired > tuning.cooldown
        else { return false }

        lastFired = time
        reversals.removeAll()
        travelSinceReversal = 0
        return true
    }
}
