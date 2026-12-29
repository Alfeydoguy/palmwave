import CoreGraphics
import Foundation

/// Thumb, index and middle finger out, ring and little finger curled (a German "three"), held still.
/// It works the same in both modes, so it lives outside the two engines.
public struct ModeSwitch: Sendable {
    private struct Hold { var since: TimeInterval; var lastSeen: TimeInterval; var anchor: CGPoint; var fired = false }
    private var hold: Hold?

    public init() {}

    /// True from the switch until the hand has let go of the pose. Nothing else may react to the hand in that time.
    public var isDone: Bool { hold?.fired == true }

    /// True once per hold.
    public mutating func process(_ frame: HandFrame, sleeping: Bool = false) -> Bool {
        let t = frame.time
        guard let hand = PointingHand(frame), hand.isThree, hand.height < Tuning.switchLowLimit,
              frame.meanConfidence >= Tuning.clearConfidence, let place = hand.place else {
            if let h = hold, t - h.lastSeen > (h.fired ? Tuning.release : sleeping ? Tuning.sleepingDropout : Tuning.dropout) { hold = nil }
            return false
        }
        // A long gap without frames also ends a hold.
        guard var h = hold, t - h.lastSeen <= Tuning.release else { hold = Hold(since: t, lastSeen: t, anchor: place); return false }
        h.lastSeen = t
        if !h.fired, HandMeasure.distance(place, h.anchor) > Tuning.switchStillness * hand.scale { h.since = t; h.anchor = place }
        let fires = !h.fired && t - h.since >= Tuning.switchHold
        if fires { h.fired = true }
        hold = h
        return fires
    }
}
