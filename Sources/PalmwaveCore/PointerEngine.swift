import CoreGraphics
import Foundation

/// What an active hand controls. Only one at a time.
public enum ControlMode: String, Sendable { case command, pointer }

public struct PointerSettings: Sendable, Equatable {
    /// 1 is the normal speed.
    public var speed: Double
    /// 1 is normal. Higher is steadier but slower to react.
    public var smoothing: Double
    /// 0 to 1. See Tuning.pointerAcceleration.
    public var acceleration: Double
    /// 0 to 1. See Tuning.sticky.
    public var sticky: Double
    /// True: the index fingertip steers the pointer. False: the knuckles do, so the whole hand has to move.
    public var followsFinger: Bool
    public init(speed: Double = 1, smoothing: Double = 1, acceleration: Double = Tuning.pointerAcceleration,
                sticky: Double = Tuning.sticky, followsFinger: Bool = true) {
        self.sticky = sticky
        self.followsFinger = followsFinger
        self.speed = speed; self.smoothing = smoothing; self.acceleration = acceleration
    }
    /// Screen points per hand size at this hand speed. Rises in a smooth S curve, then steadily up to the top speed.
    func gain(at handSpeed: Double) -> Double {
        let m = min(1, max(0, (handSpeed - Tuning.pointerSlowSpeed) / (Tuning.pointerFastSpeed - Tuning.pointerSlowSpeed)))
        let top = min(1, max(0, (handSpeed - Tuning.pointerFastSpeed) / (Tuning.pointerTopSpeed - Tuning.pointerFastSpeed)))
        return Tuning.pointerGain * speed * (1 + 6 * acceleration * (m * m * (3 - 2 * m) + top))
    }
}

/// Smooths a lot when the hand is slow and little when it is fast.
struct OneEuro {
    private var value: Double
    private var speed = 0.0
    init(_ v: Double) { value = v }

    private static func alpha(_ cutoff: Double, _ dt: Double) -> Double { 1 / (1 + 1 / (2 * .pi * cutoff * dt)) }

    /// `size` turns the speed into hand sizes per second, so distance from the camera does not matter.
    mutating func next(_ v: Double, dt: Double, size: Double, smoothing: Double) -> Double {
        speed += Self.alpha(1, dt) * ((v - value) / dt - speed)
        let cutoff = Tuning.pointerCutoff / smoothing + Tuning.pointerCutoffPerSpeed * abs(speed) / size
        value += Self.alpha(cutoff, dt) * (v - value)
        return value
    }
}

/// A pointing index finger moves the pointer. A fist or an open hand holds it still.
/// Hand frames in, pointer movement (in screen points) out. Movement is always relative, like a trackpad,
/// so there is no hand position that could make the pointer jump.
public struct PointerEngine: Sendable {
    /// Hold: the hand is up but not pointing, so the pointer stays where it is.
    public enum State: String, Sendable { case idle, moving, hold }
    public private(set) var state = State.idle
    /// False when the hand rests low or is gone, so that a hand on the desk does not keep Palmwave awake.
    public var isUsingHand: Bool { state != .idle }

    /// Tap: press and release at once. Right: the same with the right button. Up: whichever is down.
    public enum Button: String, Sendable { case down, up, tap, right, rightDown }
    /// What the left button must do after the latest frame, once the returned movement is done.
    public private(set) var button: Button?
    public private(set) var isPinching = false
    public private(set) var isDragging = false
    private var pressKnuckles: [JointName: CGPoint] = [:]

    private struct Track: Sendable {
        var x = OneEuro(0), y = OneEuro(0)
        /// Movement since the start: measured, and already sent to the pointer.
        var raw = CGPoint.zero, applied = CGPoint.zero
        /// The joints that steer.
        var points: [JointName: CGPoint]
        var scale: Double
        /// Averaged hand speed, for acceleration.
        var speed = 0.0
    }
    private var track: Track?
    /// The latest movements sent, for the rewind.
    private var recent: [(time: TimeInterval, move: CGVector)] = []
    private var pointFrames = 0
    private var otherFrames = 0
    private var lastSeen = -Double.infinity
    private var lastPointing = -Double.infinity
    /// Latest pinch distances, to find when the fingers began to close.
    private var pinches: [(time: TimeInterval, distance: Double)] = []
    private var pinchFrames = 0
    private var openFrames = 0
    private var pinchSeen = -Double.infinity
    private var thumbSeen = -Double.infinity
    private var frozenUntil = -Double.infinity
    /// The fingers must be seen apart before each click.
    private var canPinch = false
    /// Set while the tips touch but it is not yet clear whether this is a click or a fist.
    private var closed: Closed?
    private struct Closed {
        let time: TimeInterval, knuckles: [JointName: CGPoint], fingers: Fingers
        /// How many frames clearly showed a pinch and not a fist.
        var frames = 0, clear = 0
    }
    /// Which button the pinch holds, and the lowest index finger since the thumb was last seen.
    private var holdsRight = false
    private var lowestIndex = Double.infinity

    public init() {}

    /// While pinched: keeps the pointer still, drags once the hand has clearly moved, and notices the end.
    private mutating func hold(_ hand: PointingHand?, _ t: TimeInterval, _ settings: PointerSettings) -> CGVector {
        // When only the thumb is hidden, the index finger tells whether the hand is still closed.
        let hidden = hand.flatMap { h in h.pinch == nil && !h.sideways && t - thumbSeen < Tuning.hiddenTime ? h.indexRise : nil }
            .map { $0 > lowestIndex + Tuning.hiddenRise ? Tuning.clickOpen : 0 }  // Open, but one such frame is not enough.
        if let hand, let d = hidden ?? hand.pinch.map({ holdsRight ? min($0, hand.middlePinch ?? $0) : $0 }) {
            let dt = t - pinchSeen
            pinchSeen = t; lastSeen = t
            // Tilting the hand also raises the index finger, so compare only with the time since the thumb was last seen.
            if hand.pinch != nil { thumbSeen = t; lowestIndex = hand.indexRise ?? .infinity }
            else if let rise = hand.indexRise { lowestIndex = min(lowestIndex, rise) }
            if d <= Tuning.clickEnd {
                openFrames = 0
                if !isDragging {
                    guard let moved = Self.average(from: pressKnuckles, to: hand.knuckles),
                          hypot(moved.dx, moved.dy) > Tuning.dragStart * hand.scale else { return .zero }
                    isDragging = true; track = nil
                }
                if dt > Tuning.pointerGap { track = nil }
                // The knuckles steer, because the fingertips are busy pinching.
                return steer(hand.knuckles, scale: hand.scale, dt: dt, t, settings)
            }
            openFrames += 1
            track = nil  // Opening the fingers must not move what is being dropped.
            guard openFrames >= 2 || d > Tuning.clickOpen else { return .zero }
            canPinch = true
        } else if t - pinchSeen < Tuning.clickLost { return .zero }
        isPinching = false; isDragging = false
        button = .up
        frozenUntil = t + Tuning.clickSettle
        state = .moving; otherFrames = 0; pinchFrames = 0
        track = nil; recent = []; pinches = []
        return .zero
    }

    /// Average movement of the joints seen both times, so a missing one does not cause a jump.
    private static func average(from a: [JointName: CGPoint], to b: [JointName: CGPoint]) -> CGVector? {
        let both = b.compactMap { name, p in a[name].map { CGVector(dx: p.x - $0.x, dy: p.y - $0.y) } }
        guard !both.isEmpty else { return nil }
        return CGVector(dx: both.map(\.dx).reduce(0, +) / Double(both.count), dy: both.map(\.dy).reduce(0, +) / Double(both.count))
    }

    private enum Pinch { case none, closed, press, tap, right, rightPress }
    private enum Fingers { case one, two, unclear }
    /// One or two fingers, for the latest frames with the fingers apart.
    private var fingers: [(time: TimeInterval, two: Bool)] = []

    private func fingersBeforePinch(_ t: TimeInterval) -> Fingers {
        // Counted back from the last frame with the fingers apart, because closing takes a moment too.
        guard let last = fingers.last?.time, t - last <= Tuning.clickAfterPointing else { return .one }
        let seen = fingers.filter { last - $0.time <= Tuning.twoFingersTime }
        guard seen.contains(where: \.two) else { return .one }
        let share = Double(seen.filter(\.two).count) / Double(seen.count)
        return share >= Tuning.twoFingersShare ? .two : share <= 1 - Tuning.twoFingersShare ? .one : .unclear
    }

    /// A two-finger pinch that stays closed or moves. A fist must not count, so most frames must clearly show a pinch.
    private mutating func holdsLongEnough(_ hand: PointingHand, _ t: TimeInterval) -> Bool {
        guard var c = closed, c.fingers == .two, !hand.sideways else { return false }
        let gap = hand.pinch.map { min($0, hand.middlePinch ?? $0) }
        guard (gap ?? 0) < Tuning.clickEnd, let lead = hand.lead, lead < Tuning.pointStart || gap != nil else { return false }
        c.frames += 1
        if (hand.indexClear ?? 0) >= Tuning.rightClear || lead >= Tuning.rightLead { c.clear += 1 }
        closed = c
        guard Double(c.clear) >= Tuning.rightShare * Double(c.frames) else { return false }
        let moved = Self.average(from: c.knuckles, to: hand.knuckles).map { hypot($0.dx, $0.dy) } ?? 0
        return t - c.time >= Tuning.rightHold
            || t - c.time >= Tuning.rightMoveAfter && moved > Tuning.dragStart * hand.scale
    }

    /// Follows the fingers from closing to a press, a tap, or nothing (a fist).
    private mutating func pinch(_ hand: PointingHand, _ t: TimeInterval) -> Pinch {
        if holdsLongEnough(hand, t) { return .rightPress }
        guard let index = hand.pinch else {
            // The thumb can hide behind the fingers during a pinch. If the index finger also came down, the hand has closed.
            guard closed == nil, canPinch, !hand.sideways, let lead = hand.lead, lead < Tuning.pointEnd,
                  t - lastPointing <= Tuning.clickAfterPointing else { return .none }
            closed = Closed(time: t, knuckles: hand.knuckles, fingers: fingersBeforePinch(t))
            canPinch = false; pinchFrames = 0
            return .closed
        }
        if index > Tuning.clickOpen, let two = hand.twoFingers {
            fingers.removeAll { t - $0.time > Tuning.clickAfterPointing }
            fingers.append((t, two))
        }
        let before = closed?.fingers ?? fingersBeforePinch(t)
        // With two fingers, the thumb may meet either tip.
        let d = before == .two ? min(index, hand.middlePinch ?? index) : index
        pinches.removeAll { t - $0.time > Tuning.clickRewind }
        pinches.append((t, d))
        if d > Tuning.clickEnd { canPinch = true }

        var result = Pinch.none
        if closed == nil {
            guard d < Tuning.clickStart, canPinch, !hand.sideways, t - lastPointing <= Tuning.clickAfterPointing else { return .none }
            closed = Closed(time: t, knuckles: hand.knuckles, fingers: before)
            canPinch = false; pinchFrames = 0
            result = .closed
        }
        guard let c = closed else { return .none }
        if d < Tuning.clickStart {
            let clear = hand.sideways ? 0 : hand.indexClear ?? 0
            pinchFrames = clear < Tuning.clickClear ? 0 : pinchFrames + 1
            let sure = d < Tuning.clickTouch && clear >= Tuning.clickClear
            // A right click waits for the release, so the right button is never held.
            if c.fingers == .one, t - c.time <= Tuning.clickDecide, sure || pinchFrames >= Tuning.clickFrames { closed = nil; return .press }
        } else if d > Tuning.clickOpen, (hand.lead ?? 0) >= Tuning.pointStart {
            closed = nil
            let moved = hand.knuckles.compactMap { n, p in c.knuckles[n].map { HandMeasure.distance($0, p) } }.min() ?? .infinity
            if t - c.time <= Tuning.clickTap, moved <= Tuning.clickTapMove * hand.scale * Tuning.knuckleWidth {
                switch c.fingers {
                case .one: return .tap
                case .two: return .right
                case .unclear: return .none
                }
            }
        } else if d > Tuning.clickEnd, t - c.time > Tuning.clickTap {
            closed = nil
        }
        return result
    }

    /// Undoes the movement since the fingers began to close.
    private func undoClosing(_ t: TimeInterval) -> CGVector {
        var i = pinches.count - 1
        while i > 0, pinches[i - 1].distance > pinches[i].distance + Tuning.clickClosing { i -= 1 }
        return i >= 0 ? undo(since: pinches[i].time) : .zero
    }

    private func undo(since: TimeInterval) -> CGVector {
        recent.filter { $0.time > since }.reduce(CGVector.zero) { CGVector(dx: $0.dx - $1.move.dx, dy: $0.dy - $1.move.dy) }
    }

    public mutating func process(_ frame: HandFrame, settings: PointerSettings) -> CGVector {
        let t = frame.time
        button = nil
        let seen = PointingHand(frame)
        if isPinching { return hold(seen, t, settings) }
        if let seen {
            let found = pinch(seen, t)
            switch found {
            case .none: break
            case .closed:
                // Go back to the target now, because a fist would forget the way.
                lastSeen = t
                let back = undoClosing(t)
                track = nil
                recent.append((t, back))  // So that undoing further for a fist comes out right.
                return back
            case .press, .rightPress:
                holdsRight = found == .rightPress
                // The right button waited, so the pointer already went back, and the hand may have moved on.
                let back = holdsRight ? .zero : undoClosing(t)
                isPinching = true; button = holdsRight ? .rightDown : .down; openFrames = 0
                pressKnuckles = holdsRight ? closed?.knuckles ?? seen.knuckles : seen.knuckles
                closed = nil; canPinch = false
                lowestIndex = seen.indexRise ?? .infinity
                pinchSeen = t; thumbSeen = t; lastSeen = t
                state = .moving; otherFrames = 0; track = nil; recent = []
                return back
            case .tap, .right:
                button = found == .tap ? .tap : .right
                lastSeen = t; lastPointing = t; frozenUntil = t + Tuning.clickSettle
                state = .moving; otherFrames = 0; track = nil; recent = []; pinches = []
                return .zero
            }
        }
        guard let hand = seen, hand.height < Tuning.pointerLowLimit else {
            if seen != nil || t - lastSeen > Tuning.dropout { state = .idle; track = nil; pointFrames = 0; canPinch = false; closed = nil }
            return .zero
        }
        let dt = t - lastSeen
        lastSeen = t
        if dt > Tuning.pointerGap { track = nil }
        if t < frozenUntil { track = nil; lastPointing = t; return .zero }
        // Fingers this close are about to click (or make a fist), so do not follow them.
        // The same while a two-finger pinch may become a right click, even with a hidden thumb.
        let closing = (hand.pinch ?? 1) < Tuning.clickEnd
            || closed.map { $0.fingers == .two && t - $0.time <= Tuning.rightHold && (hand.lead ?? 0) < Tuning.pointStart } ?? false

        let shape = hand.shape(already: state == .moving)
        if state == .moving {
            if shape == .other {
                otherFrames += 1
                track = nil  // Do not move while the hand changes shape.
                guard otherFrames >= Tuning.pointEndFrames else { return .zero }
                state = .hold; pointFrames = 0
                defer { recent = [] }
                guard settings.followsFinger else { return .zero }
                return undo(since: t - Tuning.pointerRewind - 0.0001)
            }
            otherFrames = 0
        } else {
            // After a fist, the hand may be lower than for a fresh start.
            guard shape == .pointing, state == .hold || hand.height < Tuning.pointerStartLimit else { pointFrames = 0; return .zero }
            pointFrames += 1
            guard pointFrames >= Tuning.pointStartFrames else { return .zero }
            state = .moving; track = nil; otherFrames = 0; recent = []
        }
        lastPointing = t
        if closing { track = nil; return .zero }
        let points = settings.followsFinger ? hand.tip : hand.knuckles
        let scale = hand.scale * (settings.followsFinger ? Tuning.fingerReach : 1)
        return steer(points, scale: scale, dt: dt, t, settings)
    }

    /// Turns the movement of these joints into pointer movement.
    private mutating func steer(_ points: [JointName: CGPoint], scale: Double, dt: TimeInterval, _ t: TimeInterval, _ settings: PointerSettings) -> CGVector {
        guard var k = track, dt > 0 else { track = Track(points: points, scale: scale); return .zero }

        guard let step = Self.average(from: k.points, to: points), hypot(step.dx, step.dy) <= Tuning.pointerMaxSpeed * k.scale * max(dt, 1.0 / 30) else {
            track = Track(points: points, scale: scale); return .zero
        }
        k.points = points
        k.scale += 0.1 * (scale - k.scale)
        k.raw.x += step.dx; k.raw.y += step.dy
        let x = k.x.next(k.raw.x, dt: dt, size: k.scale, smoothing: settings.smoothing)
        let y = k.y.next(k.raw.y, dt: dt, size: k.scale, smoothing: settings.smoothing)
        // The dead zone is measured from the last applied position, so slow movement adds up and still counts.
        let dx = (x - k.applied.x) / k.scale, dy = (y - k.applied.y) / k.scale
        let length = hypot(dx, dy)
        k.speed += (1 - exp(-dt / Tuning.pointerSpeedTime)) * (max(0, length - Tuning.pointerDeadZone) / dt - k.speed)
        guard length > Tuning.pointerDeadZone else { track = k; return .zero }
        let share = (length - Tuning.pointerDeadZone) / length
        k.applied.x += dx * share * k.scale
        k.applied.y += dy * share * k.scale
        track = k

        let gain = settings.gain(at: k.speed)
        let move = CGVector(dx: dx * share * gain, dy: dy * share * gain)
        recent.removeAll { t - $0.time > Tuning.clickRewind }
        recent.append((t, move))
        return move
    }
}

/// Numbers the clicks: 1 for a click, 2 for a double click, 3 for a triple click, as macOS expects.
public struct ClickCounter: Sendable {
    private var count = 0, time = -Double.infinity, place = CGPoint.zero
    public init() {}
    public mutating func press(at p: CGPoint, time t: TimeInterval, interval: TimeInterval) -> Int {
        count = t - time <= interval && HandMeasure.distance(p, place) < 5 && count < 3 ? count + 1 : 1
        time = t; place = p
        return count
    }
}

public enum Displays {
    /// The nearest point that is on a display. Rectangles use CGEvent coordinates (top-left origin).
    public static func clamp(_ p: CGPoint, to displays: [CGRect]) -> CGPoint {
        let inside = displays.map {
            CGPoint(x: min(max(p.x, $0.minX), $0.maxX - 1), y: min(max(p.y, $0.minY), $0.maxY - 1))
        }
        return inside.min { HandMeasure.distance($0, p) < HandMeasure.distance($1, p) } ?? p
    }
}
