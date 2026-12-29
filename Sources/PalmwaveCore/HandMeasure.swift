import CoreGraphics
import Foundation

public enum Pose: String, Codable, Sendable { case openPalm, fist, threeFingers, pinch }

/// Distances and finger shapes for one frame. Nil when the hand size cannot be measured.
public struct HandMeasure: Sendable {
    public enum Finger: Sendable { case extended, curled, between }

    private let frame: HandFrame
    /// Wrist to middle knuckle. All other distances are divided by this.
    public let size: Double
    /// Middle knuckle: the steadiest point for whole-hand movement.
    public let center: CGPoint

    public init?(_ frame: HandFrame) {
        self.frame = frame
        guard let wrist = Self.point(frame, .wrist), let knuckle = Self.point(frame, .middleMCP) else { return nil }
        size = Self.distance(wrist, knuckle)
        center = knuckle
        guard size > 0.02 else { return nil }
    }

    private static func point(_ f: HandFrame, _ n: JointName) -> CGPoint? {
        f.reliable(n).map { CGPoint(x: $0.point.x * f.aspect, y: $0.point.y) }
    }
    static func distance(_ a: CGPoint, _ b: CGPoint) -> Double { hypot(a.x - b.x, a.y - b.y) }

    private func ratio(_ pip: JointName, _ tip: JointName) -> Double? {
        guard let w = Self.point(frame, .wrist), let p = Self.point(frame, pip), let t = Self.point(frame, tip) else { return nil }
        return Self.distance(t, w) / max(Self.distance(p, w), 0.001)
    }
    private func finger(_ pip: JointName, _ tip: JointName) -> Finger? {
        guard let ratio = ratio(pip, tip) else { return nil }
        return ratio >= Tuning.extendedRatio ? .extended : ratio <= Tuning.curledRatio ? .curled : .between
    }
    public var index: Finger? { finger(.indexPIP, .indexTip) }
    public var middle: Finger? { finger(.middlePIP, .middleTip) }
    public var ring: Finger? { finger(.ringPIP, .ringTip) }
    public var little: Finger? { finger(.littlePIP, .littleTip) }

    private var littleOpen: Bool? { ratio(.littlePIP, .littleTip).map { $0 >= Tuning.littleOpenRatio } }

    public var isRaised: Bool { center.y < Tuning.raisedLimit }
    /// Index, middle and ring are straight. Enough for a swipe, where the little finger often blurs.
    public var isOpen: Bool { [index, middle, ring].allSatisfy { $0 == .extended } }
    /// Degrees away from fingers pointing straight up.
    public var tilt: Double {
        guard let w = Self.point(frame, .wrist) else { return 180 }
        return abs(atan2(center.x - w.x, w.y - center.y)) * 180 / .pi
    }
    public var isClearWakePalm: Bool {
        pose == .openPalm && isRaised && tilt <= Tuning.wakeTilt && frame.meanConfidence >= Tuning.wakeConfidence
    }

    /// Thumb tip to index tip, in hand sizes.
    public var pinchDistance: Double? {
        guard let t = Self.point(frame, .thumbTip), let i = Self.point(frame, .indexTip) else { return nil }
        return Self.distance(t, i) / size
    }

    public var isFist: Bool { [index, middle, ring, little].allSatisfy { $0 == .curled } }

    /// The one matching pose. Nil if none match or if two match.
    public var pose: Pose? {
        var found: [Pose] = []
        let pinch = pinchDistance
        if isOpen, littleOpen == true, pinch.map({ $0 > Tuning.pinchEnd }) ?? true {
            found.append(.openPalm)
        }
        if isFist { found.append(.fist) }
        if isOpen, littleOpen == false, pinch.map({ $0 > Tuning.pinchEnd }) ?? true { found.append(.threeFingers) }
        // In a fist the thumb is also near the index finger, so a pinch needs the other fingers open.
        if let pinch, pinch < Tuning.pinchStart, let middle, let ring, middle != .curled, ring != .curled {
            found.append(.pinch)
        }
        return found.count == 1 ? found[0] : nil
    }
}

/// Measures a pointing hand without the wrist. When a finger aims at the screen, the hand tips toward the camera
/// and looks half as long, but it stays almost as wide.
public struct PointingHand: Sendable {
    public enum Shape: Sendable { case pointing, other, unclear }
    static let knuckleNames: [JointName] = [.indexMCP, .middleMCP, .ringMCP, .littleMCP]

    /// Knuckles hardly move in a pinch.
    let knuckles: [JointName: CGPoint]
    /// The last two joints of the index finger. Their average shakes less than the tip alone.
    let tip: [JointName: CGPoint]
    /// Thumb tip to index tip in knuckle widths, or nil if one is not visible.
    public let pinch: Double?
    /// Thumb tip to middle tip in knuckle widths, for the two-finger pinch.
    public let middlePinch: Double?
    /// Pointing with index and middle finger. Nil when it is not visible. See Tuning.twoFingers.
    public let twoFingers: Bool?
    /// Thumb, index and middle finger out, ring and little finger curled. See Tuning.switchThumbOut.
    public let isThree: Bool
    /// Index tip above its knuckle, in knuckle widths.
    public let indexRise: Double?
    /// Halfway between the index and little finger knuckles.
    let place: CGPoint?
    /// Index tip to the nearest other fingertip (not the thumb) in knuckle widths. See Tuning.clickClear.
    public let indexClear: Double?
    /// The hand size it would have if it were upright.
    public let scale: Double
    public let height: Double
    /// See Tuning.pointStart. Nil when the fingertips are not visible.
    public let lead: Double?
    /// The fingertips say nothing useful when the hand is turned sideways. See Tuning.pointMinWidth.
    public let sideways: Bool

    public init?(_ f: HandFrame) {
        func p(_ n: JointName) -> CGPoint? { f.reliable(n).map { CGPoint(x: $0.point.x * f.aspect, y: $0.point.y) } }
        var k: [JointName: CGPoint] = [:]
        for n in Self.knuckleNames { k[n] = p(n) }
        // A finger aimed at the camera can hide its own knuckle. Then the middle one takes its place.
        guard let index = k[.indexMCP] ?? k[.middleMCP], let far = k[.littleMCP] ?? k[.ringMCP] else { return nil }
        // Each missing outer knuckle leaves about 0.7 of the width.
        if k[.indexMCP] == nil && k[.littleMCP] == nil { return nil }
        let width = HandMeasure.distance(index, far) / (k[.indexMCP] == nil || k[.littleMCP] == nil ? 0.7 : 1)
        guard width > 0.02 else { return nil }
        knuckles = k
        var end: [JointName: CGPoint] = [:]
        for n in [JointName.indexTip, .indexDIP] { end[n] = p(n) }
        tip = end
        if let a = p(.thumbTip), let b = p(.indexTip) { pinch = HandMeasure.distance(a, b) / width } else { pinch = nil }
        if let a = p(.thumbTip), let b = p(.middleTip) { middlePinch = HandMeasure.distance(a, b) / width } else { middlePinch = nil }
        let otherTips = [JointName.middleTip, .ringTip, .littleTip].compactMap(p)
        indexClear = p(.indexTip).flatMap { i in otherTips.map { HandMeasure.distance(i, $0) / width }.min() }
        scale = width / Tuning.knuckleWidth
        if let wrist = p(.wrist), let middle = k[.middleMCP] {
            sideways = width < Tuning.pointMinWidth * HandMeasure.distance(wrist, middle)
        } else { sideways = false }
        height = k.values.map(\.y).reduce(0, +) / Double(k.count)

        func rise(_ tip: JointName, _ knuckle: JointName) -> Double? {
            guard let t = p(tip), let m = k[knuckle] else { return nil }
            return (m.y - t.y) / width
        }
        if let middle = rise(.middleTip, .middleMCP),
           let next = [rise(.ringTip, .ringMCP), rise(.littleTip, .littleMCP)].compactMap({ $0 }).max() {
            twoFingers = middle - next >= Tuning.twoFingers
        } else { twoFingers = nil }
        indexRise = rise(.indexTip, .indexMCP) ?? rise(.indexTip, .middleMCP)
        if let i = rise(.indexTip, .indexMCP), let m = rise(.middleTip, .middleMCP), let r = rise(.ringTip, .ringMCP),
           let l = rise(.littleTip, .littleMCP), let thumb = p(.thumbTip), let joint = p(.thumbMP),
           let knuckle = k[.indexMCP], let end = k[.littleMCP] {
            let out = ((thumb.x - knuckle.x) * (knuckle.x - end.x) + (thumb.y - knuckle.y) * (knuckle.y - end.y)) / (width * width)
            isThree = !sideways && min(i, m) - max(r, l) >= Tuning.switchFingers && i >= Tuning.switchUpright
                && out >= Tuning.switchThumbOut && HandMeasure.distance(thumb, joint) / width >= Tuning.switchThumbLength
        } else { isThree = false }
        place = k[.indexMCP].flatMap { a in k[.littleMCP].map { CGPoint(x: (a.x + $0.x) / 2, y: (a.y + $0.y) / 2) } }
        let others = [rise(.middleTip, .middleMCP), rise(.ringTip, .ringMCP), rise(.littleTip, .littleMCP)].compactMap { $0 }.sorted()
        if let i = rise(.indexTip, .indexMCP) ?? rise(.indexTip, .middleMCP), others.count >= 2 { lead = i - others[others.count / 2] } else { lead = nil }
    }

    /// `already` makes it easier to keep pointing than to start.
    public func shape(already: Bool) -> Shape {
        if sideways { return .other }
        guard let lead else { return .unclear }
        return lead >= (already ? Tuning.pointEnd : Tuning.pointStart) ? .pointing : .other
    }
}
