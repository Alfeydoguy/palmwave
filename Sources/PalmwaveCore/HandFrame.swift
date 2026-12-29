import CoreGraphics
import Foundation

public enum JointName: String, Codable, CaseIterable, Sendable {
    case wrist
    case thumbCMC, thumbMP, thumbIP, thumbTip
    case indexMCP, indexPIP, indexDIP, indexTip
    case middleMCP, middlePIP, middleDIP, middleTip
    case ringMCP, ringPIP, ringDIP, ringTip
    case littleMCP, littlePIP, littleDIP, littleTip
}

public struct Joint: Codable, Sendable, Equatable {
    /// 0 to 1, top-left origin, mirrored: moving the hand to your right increases X.
    public var point: CGPoint
    public var confidence: Float
    public init(point: CGPoint, confidence: Float) { self.point = point; self.confidence = confidence }
}

public struct HandFrame: Codable, Sendable {
    public var time: TimeInterval
    /// Picture width divided by height. Needed to compare X and Y distances fairly.
    public var aspect: Double
    public var joints: [JointName: Joint]

    public init(time: TimeInterval, aspect: Double, joints: [JointName: Joint]) {
        self.time = time; self.aspect = aspect; self.joints = joints
    }

    /// The joint, or nil if it is missing or too uncertain to use.
    public func reliable(_ name: JointName) -> Joint? {
        guard let j = joints[name], j.confidence >= Tuning.minConfidence else { return nil }
        return j
    }

    /// Missing joints count as zero.
    public var meanConfidence: Float {
        joints.values.map(\.confidence).reduce(0, +) / Float(JointName.allCases.count)
    }

    public var reliableCount: Int { JointName.allCases.filter { reliable($0) != nil }.count }

    /// The wrist and middle knuckle give the hand size, so without them no gesture can be measured.
    public var hasHand: Bool { reliable(.wrist) != nil && reliable(.middleMCP) != nil }
}

public enum Coordinates {
    /// Vision (lower-left origin, camera's view) to Palmwave (top-left origin, mirrored).
    public static func fromVision(_ p: CGPoint) -> CGPoint { CGPoint(x: 1 - p.x, y: 1 - p.y) }
    /// Palmwave to AVFoundation capture device (top-left origin, camera's view).
    public static func toCaptureDevice(_ p: CGPoint) -> CGPoint { CGPoint(x: 1 - p.x, y: p.y) }
}
