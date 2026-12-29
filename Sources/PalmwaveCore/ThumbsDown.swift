import CoreGraphics
import Foundation

/// A closed hand with the thumb pointing down, held still. It pauses Palmwave from both modes and from Sleeping.
public struct ThumbsDown: Sendable {
    private struct Hold { var since: TimeInterval; var lastSeen: TimeInterval; var anchor: CGPoint; var fired = false }
    private var hold: Hold?

    public init() {}

    /// True while the pose is there. Nothing else may react to the hand then, because it is also a fist.
    public var isShowing: Bool { hold != nil }

    /// True once per hold.
    public mutating func process(_ frame: HandFrame, sleeping: Bool = false) -> Bool {
        let t = frame.time
        guard frame.meanConfidence >= Tuning.clearConfidence, let hand = Self.measure(frame) else {
            if let h = hold, t - h.lastSeen > (sleeping ? Tuning.sleepingDropout : Tuning.dropout) { hold = nil }
            return false
        }
        // A long gap without frames also ends a hold.
        guard var h = hold, t - h.lastSeen <= Tuning.release else { hold = Hold(since: t, lastSeen: t, anchor: hand.place); return false }
        h.lastSeen = t
        if !h.fired, HandMeasure.distance(hand.place, h.anchor) > Tuning.thumbsDownStillness * hand.size { h.since = t; h.anchor = hand.place }
        let fires = !h.fired && t - h.since >= Tuning.thumbsDownHold
        if fires { h.fired = true }
        hold = h
        return fires
    }

    /// Where the hand is and how big, or nil if it is not a thumbs down.
    static func measure(_ f: HandFrame) -> (place: CGPoint, size: Double)? {
        func p(_ n: JointName) -> CGPoint? { f.reliable(n).map { CGPoint(x: $0.point.x * f.aspect, y: $0.point.y) } }
        guard let tip = p(.thumbTip), let base = p(.thumbMP), let wrist = p(.wrist), let knuckle = p(.middleMCP) else { return nil }
        let size = HandMeasure.distance(wrist, knuckle)
        guard size > 0.02 else { return nil }
        let fingers: [(JointName, JointName, JointName)] = [(.indexMCP, .indexPIP, .indexTip), (.middleMCP, .middlePIP, .middleTip),
                                                            (.ringMCP, .ringPIP, .ringTip), (.littleMCP, .littlePIP, .littleTip)]
        // Y grows downward. The thumb points down...
        guard tip.y - base.y >= Tuning.thumbsDownLength * size, abs(tip.x - base.x) <= tip.y - base.y else { return nil }
        // ...and is the lowest part of the hand. In a normal fist that is the wrist.
        let others = [wrist] + fingers.flatMap { [p($0.0), p($0.1), p($0.2)] }.compactMap { $0 }
        guard others.count >= 7, tip.y - others.map(\.y).max()! >= Tuning.thumbsDownBelow * size else { return nil }
        let reach = fingers.compactMap { k, _, t in p(k).flatMap { a in p(t).map { HandMeasure.distance(a, $0) / size } } }
        guard reach.count >= 2, reach.allSatisfy({ $0 <= Tuning.thumbsDownCurled }) else { return nil }
        return (knuckle, size)
    }
}
