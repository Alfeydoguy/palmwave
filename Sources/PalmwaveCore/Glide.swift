import CoreGraphics
import Foundation

/// Spreads each camera frame's movement over the time until the next frame, so the pointer glides instead of hopping.
public struct Glide: Sendable {
    private var left = CGVector.zero
    private var last: TimeInterval = 0
    private var end: TimeInterval = 0

    public init() {}
    public var isDone: Bool { left == .zero }

    /// Anything left from the previous movement is added to this one, so no distance gets lost.
    public mutating func add(_ move: CGVector, at now: TimeInterval, over time: TimeInterval) {
        left.dx += move.dx; left.dy += move.dy
        last = now
        end = now + min(Tuning.glideMax, max(Tuning.glideMin, time))
    }

    /// Everything that is left, at once.
    public mutating func finish() -> CGVector { defer { left = .zero }; return left }

    /// The part to move now.
    public mutating func step(at now: TimeInterval) -> CGVector {
        let share = now >= end ? 1 : max(0, (now - last) / (end - last))
        let part = share == 1 ? left : CGVector(dx: left.dx * share, dy: left.dy * share)
        left = share == 1 ? .zero : CGVector(dx: left.dx - part.dx, dy: left.dy - part.dy)
        last = now
        return part
    }
}
