import CoreGraphics
import Foundation

public enum HandGesture: String, Codable, CaseIterable, Sendable {
    case wake, fist, threeFingers, volumeUp, volumeDown, swipeLeft, swipeRight
}

/// Hand frames in, gestures out. No camera, no system events, no clock of its own.
public struct GestureEngine: Sendable {
    /// What the hand looks like now, for the debug view.
    public private(set) var pose: Pose?

    private struct Hold { var pose: Pose; var since: TimeInterval; var lastSeen: TimeInterval; var anchor: CGPoint; var fired = false }
    private struct Pinch { var anchorY: Double; var size: Double; var lastSeen: TimeInterval; var stepped = false }
    private struct Sample { var time: TimeInterval; var point: CGPoint; var size: Double; var open: Bool; var raised: Bool }

    private var mode = Mode.paused
    /// The pose, if the hand is raised (and, while Sleeping, clear enough to wake).
    private var holdPose: Pose?
    private var hold: Hold?
    private var pinch: Pinch?
    private var pinchCount = 0
    private var samples: [Sample] = []
    /// After three fingers, a relaxing hand closes into a fist. That fist must not count,
    /// so fist waits until the hand opens or goes away.
    private var fistWaits = false
    private var lastRaised = -Double.infinity
    private var blockedUntil = -Double.infinity
    private var lastSwipe: (gesture: HandGesture, time: TimeInterval)?

    public init() {}

    /// After a mode switch the hand also relaxes into a fist, which must not count.
    public init(fistWaits: Bool) { self.fistWaits = fistWaits }

    public mutating func process(_ frame: HandFrame, mode newMode: Mode) -> [HandGesture] {
        let t = frame.time
        if newMode != mode {
            self = GestureEngine(fistWaits: mode == .paused && fistWaits)
            mode = newMode
            if mode == .active { blockedUntil = t + Tuning.afterWake }
        }
        guard mode != .paused else { return [] }

        let hand = HandMeasure(frame)
        pose = hand?.pose
        let counts = mode == .sleeping ? hand?.isClearWakePalm == true : hand?.isRaised == true
        holdPose = counts ? pose : nil
        updateHold(hand, t)
        if hand?.isRaised == true { lastRaised = t }
        if pose == .openPalm || t - lastRaised > Tuning.release { fistWaits = false }

        if mode == .sleeping { return heldGesture(.openPalm, Tuning.wakeHold, t) ? [.wake] : [] }

        var steps: [HandGesture] = []
        updatePinch(hand, clear: frame.meanConfidence >= Tuning.clearConfidence, t, &steps)
        if pinch != nil { pose = .pinch; samples = []; return steps }
        guard t >= blockedUntil else { samples = []; return [] }

        var fired: HandGesture?
        if !fistWaits, heldGesture(.fist, Tuning.fistHold, t) { fired = .fist }
        else if frame.meanConfidence >= Tuning.clearConfidence, heldGesture(.threeFingers, Tuning.threeFingersHold, t) { fired = .threeFingers; fistWaits = true }
        else if let swipe = swipe(hand, t) { fired = swipe; lastSwipe = (swipe, t) }
        guard let fired else { return [] }
        blockedUntil = t + Tuning.afterCommand
        samples = []
        return [fired]
    }

    // MARK: Held poses

    private mutating func updateHold(_ hand: HandMeasure?, _ t: TimeInterval) {
        if var h = hold, h.pose == holdPose, let hand {
            h.lastSeen = t
            if mode == .sleeping, !h.fired,
               HandMeasure.distance(hand.center, h.anchor) > Tuning.wakeStillness * hand.size {
                h.since = t; h.anchor = hand.center  // It moved, so the hold starts again.
            }
            hold = h
            return
        }
        let patience = mode == .sleeping ? Tuning.sleepingDropout : Tuning.dropout
        if let h = hold, t - h.lastSeen <= (h.fired ? Tuning.release : patience) { return }
        if let pose = holdPose, let hand { hold = Hold(pose: pose, since: t, lastSeen: t, anchor: hand.center) } else { hold = nil }
    }

    /// True once per hold, and only on a frame that really shows the pose.
    private mutating func heldGesture(_ wanted: Pose, _ time: TimeInterval, _ t: TimeInterval) -> Bool {
        guard let h = hold, h.pose == wanted, holdPose == wanted, !h.fired, t - h.since >= time, t >= blockedUntil else { return false }
        hold?.fired = true
        return true
    }

    // MARK: Pinch

    private mutating func updatePinch(_ hand: HandMeasure?, clear: Bool, _ t: TimeInterval, _ out: inout [HandGesture]) {
        guard var p = pinch else {
            guard holdPose == .pinch, clear, t >= blockedUntil, let hand else { pinchCount = 0; return }
            pinchCount += 1
            if pinchCount >= Tuning.pinchFrames {
                pinchCount = 0
                pinch = Pinch(anchorY: hand.center.y, size: hand.size, lastSeen: t)
            }
            return
        }
        if let hand, let d = hand.pinchDistance {
            if d > Tuning.pinchEnd || hand.isFist { endPinch(t); return }
            p.lastSeen = t
            // Y grows downward, so a smaller Y means that the hand moved up.
            let step = Tuning.volumeStep * p.size
            while p.anchorY - hand.center.y >= step { out.append(.volumeUp); p.anchorY -= step; p.stepped = true }
            while hand.center.y - p.anchorY >= step { out.append(.volumeDown); p.anchorY += step; p.stepped = true }
            pinch = p
        } else if t - p.lastSeen > Tuning.dropout {
            endPinch(t)
        }
    }

    private mutating func endPinch(_ t: TimeInterval) {
        if pinch?.stepped == true { blockedUntil = t + Tuning.afterCommand }
        pinch = nil
    }

    // MARK: Swipe

    private mutating func swipe(_ hand: HandMeasure?, _ t: TimeInterval) -> HandGesture? {
        samples.removeAll { t - $0.time >= Tuning.swipeTime }
        guard let hand else { return nil }
        samples.append(Sample(time: t, point: hand.center, size: hand.size, open: hand.isOpen, raised: hand.isRaised))

        // Fast movement blurs fingers, so the hand must be open at the start and in enough of the frames.
        for (i, start) in samples.enumerated() where start.open && start.raised {
            let part = samples[i...]
            guard part.count >= 3, Double(part.filter(\.open).count) >= Tuning.swipeOpenShare * Double(part.count) else { continue }
            let dx = hand.center.x - start.point.x, dy = hand.center.y - start.point.y
            guard abs(dx) >= Tuning.swipeDistance * start.size, abs(dy) <= Tuning.swipeSlope * abs(dx) else { continue }
            let change = hand.size / start.size
            guard change <= Tuning.swipeSizeChange, change >= 1 / Tuning.swipeSizeChange else { continue }
            let tooFast = zip(part, part.dropFirst()).contains { a, b in
                abs(b.point.x - a.point.x) > Tuning.swipeMaxSpeed * start.size * (b.time - a.time)
            }
            guard !tooFast else { continue }
            let last = part[part.endIndex - 1], previous = part[part.endIndex - 2]
            guard abs(last.point.x - previous.point.x) <= Tuning.swipeMaxJump * abs(dx) else { continue }
            let found: HandGesture = dx > 0 ? .swipeRight : .swipeLeft
            if let last = lastSwipe, last.gesture != found, t - last.time < Tuning.swipeReturn {
                // Skip the rest of this movement too, or its tail could count after the wait ends.
                samples = []
                blockedUntil = t + Tuning.swipeTime
                return nil
            }
            return found
        }
        return nil
    }
}
