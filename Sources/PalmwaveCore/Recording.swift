import CoreGraphics
import Foundation

/// What Riley is asked to do in one recording.
public enum Script: String, Codable, CaseIterable, Sendable {
    case wake, fist, threeFingers, volumeUp, volumeDown, swipeLeft, swipeRight, desk, point, click, rightClick, switchMode, rightDrag, thumbsDown

    public var expected: HandGesture? { HandGesture(rawValue: rawValue) }
    public static let reps = 10
    public static let doTime: TimeInterval = 2
    public static let restTime: TimeInterval = 2
    public static let countdown: TimeInterval = 3
    public static let deskTime: TimeInterval = 300

    /// Start of each repetition, in seconds from the start of the recording.
    public var repStarts: [TimeInterval] {
        self == .desk ? [] : (0..<Self.reps).map { Double($0) * (Self.doTime + Self.restTime) }
    }
    public var duration: TimeInterval {
        self == .desk ? Self.deskTime : Double(Self.reps) * (Self.doTime + Self.restTime)
    }
}

/// Joint positions only. Never contains a picture.
public struct Recording: Codable, Sendable {
    public var script: Script
    public var aspect: Double
    /// Per frame: time in ms, then x, y, confidence (each x 10000) for every JointName. Confidence -1 means missing.
    public var frames: [[Int]] = []

    public init(script: Script, aspect: Double) { self.script = script; self.aspect = aspect }

    public mutating func add(_ f: HandFrame, start: TimeInterval) {
        var row = [Int(((f.time - start) * 1000).rounded())]
        for name in JointName.allCases {
            if let j = f.joints[name] {
                row += [j.point.x, j.point.y, Double(j.confidence)].map { Int(($0 * 10000).rounded()) }
            } else { row += [0, 0, -1] }
        }
        frames.append(row)
    }

    public var handFrames: [HandFrame] {
        frames.map { row in
            var joints: [JointName: Joint] = [:]
            for (i, name) in JointName.allCases.enumerated() where row[3 + i * 3] >= 0 {
                joints[name] = Joint(point: CGPoint(x: Double(row[1 + i * 3]) / 10000, y: Double(row[2 + i * 3]) / 10000),
                                     confidence: Float(row[3 + i * 3]) / 10000)
            }
            return HandFrame(time: Double(row[0]) / 1000, aspect: aspect, joints: joints)
        }
    }

    /// Runs the engine over the recording in one fixed mode.
    public func replay(mode: Mode) -> [(time: TimeInterval, gesture: HandGesture)] {
        var engine = GestureEngine()
        // Sleeping checks fewer frames in the real app, so drop frames here too.
        let gap = mode == .sleeping ? 1 / Tuning.sleepingFPS - 0.015 : 0
        var last = -Double.infinity
        return handFrames.flatMap { f -> [(TimeInterval, HandGesture)] in
            guard f.time - last >= gap else { return [] }
            last = f.time
            return engine.process(f, mode: mode).map { (f.time, $0) }
        }.map { (time: $0.0, gesture: $0.1) }
    }

    public struct Score: Sendable, Equatable {
        /// Repetitions where the right gesture fired (exactly once, except for volume).
        public var correct = 0
        /// Repetitions where it fired more than once. Volume repeats on purpose.
        public var doubled = 0
        /// Every gesture that should not have fired.
        public var wrong: [HandGesture] = []
        public var wrongWakes = 0
    }

    /// For the pointing recording: how much of the asked time the pointer engine saw a pointing finger,
    /// and how often it lost it.
    public func pointing() -> (share: Double, losses: Int) {
        var engine = PointerEngine(), seen = 0, asked = 0, losses = 0
        for f in handFrames {
            let before = engine.state
            _ = engine.process(f, settings: PointerSettings())
            let inRep = f.time.truncatingRemainder(dividingBy: Script.doTime + Script.restTime)
            guard inRep > 0.7, inRep < Script.doTime else { continue }  // Leaves time to react.
            asked += 1
            if engine.state == .moving { seen += 1 } else if before == .moving { losses += 1 }
        }
        return (asked == 0 ? 0 : Double(seen) / Double(asked), losses)
    }

    /// For the click recording: presses per repetition, and presses in the pauses.
    public func clicks() -> (perRep: [Int], extra: Int) {
        var engine = PointerEngine(), perRep = [Int](repeating: 0, count: Script.reps), extra = 0
        for f in handFrames {
            _ = engine.process(f, settings: PointerSettings())
            guard engine.button == .down || engine.button == .tap else { continue }
            let rep = Int(f.time / (Script.doTime + Script.restTime))
            // Reacting to the signal takes time, so a late pinch still belongs to its repetition.
            let inRep = f.time.truncatingRemainder(dividingBy: Script.doTime + Script.restTime) < Script.doTime + 0.7
            if inRep, perRep.indices.contains(rep) { perRep[rep] += 1 } else { extra += 1 }
        }
        return (perRep, extra)
    }

    /// For the right click recording: right clicks per repetition, left clicks in the pauses that ask for one, and mix-ups.
    public func rightClicks() -> (perRep: [Int], left: [Int], mixedUp: Int) {
        var engine = PointerEngine(), perRep = [Int](repeating: 0, count: Script.reps), left = perRep, mixedUp = 0
        let length = Script.doTime + Script.restTime
        for f in handFrames {
            _ = engine.process(f, settings: PointerSettings())
            guard let b = engine.button, b != .up else { continue }
            // Reacting and pinching take time, so everything is counted 1 s later than the signal.
            let t = f.time - 1, rep = Int(max(0, t) / length)
            guard perRep.indices.contains(rep) else { mixedUp += 1; continue }
            let resting = t - Double(rep) * length > Script.doTime
            if b == .right || b == .rightDown, !resting { perRep[rep] += 1 }
            else if b != .right, b != .rightDown, resting, rep % 2 == 0 { left[rep] += 1 }
            else { mixedUp += 1 }
        }
        return (perRep, left, mixedUp)
    }

    /// For the thumbs down recording: pauses per repetition.
    public func thumbsDowns() -> [Int] {
        var pose = ThumbsDown(), perRep = [Int](repeating: 0, count: Script.reps)
        for f in handFrames where pose.process(f) {
            // The hold takes 1 s and reacting about 0.6 s, so it can fire just after the time to act.
            perRep[min(Script.reps - 1, Int(max(0, f.time - 0.6) / (Script.doTime + Script.restTime)))] += 1
        }
        return perRep
    }

    /// For the right drag recording: drags per repetition with their length in seconds, and everything else that was pressed.
    public func rightDrags() -> (perRep: [Int], seconds: [Double], other: Int) {
        var engine = PointerEngine(), perRep = [Int](repeating: 0, count: Script.reps), seconds: [Double] = [], other = 0
        var down: TimeInterval?, dragged = false
        for f in handFrames {
            _ = engine.process(f, settings: PointerSettings())
            if engine.isDragging { dragged = true }
            switch engine.button {
            case .rightDown: down = f.time; dragged = false
            case .up:
                // Reacting takes time, so a drag belongs to the repetition in which it began, counted 0.4 s later.
                if let d = down, dragged {
                    perRep[min(Script.reps - 1, Int(max(0, d - 0.4) / (Script.doTime + Script.restTime)))] += 1
                    seconds.append(f.time - d)
                } else { other += 1 }
                down = nil
            case .down, .tap, .right: if engine.button != .down { other += 1 }
            case nil: break
            }
        }
        return (perRep, seconds, other)
    }

    /// For the mode switch recording: switches per repetition, and switches in the pauses.
    public func switches() -> (perRep: [Int], extra: Int) {
        var detector = ModeSwitch(), perRep = [Int](repeating: 0, count: Script.reps), extra = 0
        for f in handFrames where detector.process(f) {
            // Reacting and holding take time, so everything is counted 0.6 s later than the signal.
            let t = max(0, f.time - 0.6), length = Script.doTime + Script.restTime, rep = Int(t / length)
            if perRep.indices.contains(rep), t - Double(rep) * length <= Script.doTime { perRep[rep] += 1 } else { extra += 1 }
        }
        return (perRep, extra)
    }

    public func score() -> Score {
        var s = Score()
        guard script != .point, script != .click, script != .rightClick, script != .switchMode, script != .rightDrag, script != .thumbsDown else { return s }
        guard let expected = script.expected else {
            s.wrong = replay(mode: .active).map(\.gesture)
            s.wrongWakes = replay(mode: .sleeping).count
            return s
        }
        let events = replay(mode: script == .wake ? .sleeping : .active)
        let repeats = expected == .volumeUp || expected == .volumeDown
        s.wrong = events.filter { e in
            guard e.gesture != expected else { return false }
            // While relaxing, Riley often moves back still pinching. That really is the other volume direction.
            let resting = e.time.truncatingRemainder(dividingBy: Script.doTime + Script.restTime) >= Script.doTime
            return !(repeats && resting && (e.gesture == .volumeUp || e.gesture == .volumeDown))
        }.map(\.gesture)
        for start in script.repStarts {
            let end = start + Script.doTime + Script.restTime
            let hits = events.filter { $0.gesture == expected && $0.time >= start && $0.time < end }.count
            if hits == 1 || (repeats && hits > 1) { s.correct += 1 }
            if hits > 1 && !repeats { s.doubled += 1 }
        }
        return s
    }
}
