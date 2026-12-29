import CoreGraphics
import Foundation
import Testing
@testable import PalmwaveCore

/// Draws a simple made-up hand (21 joints, so its average confidence is `confidence`). Real recordings test the real thresholds.
func hand(_ pose: Pose?, x: Double = 0.5, y: Double = 0.6, confidence: Float = 0.9, at t: Double) -> HandFrame {
    guard let pose else { return HandFrame(time: t, aspect: 1, joints: [:]) }
    var j: [JointName: Joint] = [:]
    func put(_ n: JointName, _ dx: Double, _ dy: Double) { j[n] = Joint(point: CGPoint(x: x + dx, y: y + dy), confidence: confidence) }
    put(.wrist, 0, 0)
    let fingers: [(JointName, JointName, JointName, Double, Bool)] = [
        (.indexMCP, .indexPIP, .indexTip, -0.05, pose != .fist),
        (.middleMCP, .middlePIP, .middleTip, 0, pose != .fist),
        (.ringMCP, .ringPIP, .ringTip, 0.04, pose != .fist),
        (.littleMCP, .littlePIP, .littleTip, 0.08, pose == .openPalm || pose == .pinch),
    ]
    for (mcp, pip, tip, dx, up) in fingers {
        put(mcp, dx, -0.2); put(pip, dx, up ? -0.29 : -0.27); put(tip, dx, up ? -0.39 : -0.17)
    }
    switch pose {
    case .pinch: put(.indexTip, -0.08, -0.3); put(.thumbTip, -0.1, -0.29)
    case .openPalm: put(.thumbTip, -0.2, -0.15)
    default: put(.thumbTip, -0.02, -0.18)
    }
    for n in JointName.allCases where j[n] == nil { put(n, 0, -0.1) }
    return HandFrame(time: t, aspect: 1, joints: j)
}

/// Runs `make` at 30 fps, starting after the wait that follows waking.
private func run(_ seconds: Double, mode: Mode = .active, _ make: (Double) -> HandFrame) -> [HandGesture] {
    var e = GestureEngine()
    _ = e.process(hand(nil, at: -1), mode: mode)
    return stride(from: 0, to: seconds, by: 1.0 / 30).flatMap { e.process(make($0), mode: mode) }
}

@Test func posesAreRecognized() {
    for p in [Pose.openPalm, .fist, .threeFingers, .pinch] { #expect(HandMeasure(hand(p, at: 0))?.pose == p) }
}

@Test func heldGesturesFireOnce() {
    #expect(run(5) { hand(.fist, at: $0) } == [.fist])
    #expect(run(5) { hand(.threeFingers, at: $0) } == [.threeFingers])
    #expect(run(5, mode: .sleeping) { hand(.openPalm, at: $0) } == [.wake])
}

@Test func shortPosesDoNotFire() {
    #expect(run(2) { hand($0 < 0.2 ? .fist : nil, at: $0) }.isEmpty)
    #expect(run(2) { hand($0 < 0.3 ? .threeFingers : nil, at: $0) }.isEmpty)
    #expect(run(2, mode: .sleeping) { hand($0 < 0.8 ? .openPalm : nil, at: $0) }.isEmpty)
}

@Test func movingPalmDoesNotWake() {
    #expect(run(2, mode: .sleeping) { hand(.openPalm, x: 0.2 + 0.3 * $0, at: $0) }.isEmpty)
}

@Test func onlyWakeWorksWhileSleepingAndNothingWhilePaused() {
    #expect(run(3, mode: .sleeping) { hand(.fist, at: $0) }.isEmpty)
    #expect(run(3, mode: .paused) { hand(.fist, at: $0) }.isEmpty)
}

@Test func shortDropoutsDoNotBreakOrRepeatAHold() {
    // Every fifth frame is lost, as in Riley's Phase 0 log.
    #expect(run(5) { hand(Int(($0 * 30).rounded()) % 5 == 4 ? nil : .fist, at: $0) } == [.fist])
}

@Test func fistFiresAgainAfterRelease() {
    #expect(run(4) { hand($0 > 1.5 && $0 < 2.5 ? .openPalm : .fist, at: $0) } == [.fist, .fist])
}

@Test func commandsWaitAfterEachOther() {
    var fired: [Double] = []
    var e = GestureEngine()
    _ = e.process(hand(nil, at: -1), mode: .active)
    for t in stride(from: 0, to: 3, by: 1.0 / 30) {
        if !e.process(hand(t < 0.35 ? .fist : .threeFingers, at: t), mode: .active).isEmpty { fired.append(t) }
    }
    #expect(fired.count == 2 && fired[1] - fired[0] >= Tuning.afterCommand)
}

@Test func nothingFiresJustAfterWake() {
    var e = GestureEngine()
    _ = e.process(hand(.openPalm, at: 0), mode: .sleeping)
    let early = stride(from: 0.03, to: 0.32, by: 0.03).flatMap { e.process(hand(.openPalm, x: 0.2 + 2 * $0, at: $0), mode: .active) }
    #expect(early.isEmpty)
}

@Test func pinchMovesVolumeInSteps() {
    // The made-up hand is 0.2 tall, so one step is 0.05. Moving 0.22 gives 4 steps.
    #expect(run(1.5) { hand(.pinch, y: 0.7 - 0.22 * min($0, 1), at: $0) } == Array(repeating: .volumeUp, count: 4))
    #expect(run(1.5) { hand(.pinch, y: 0.6 + 0.22 * min($0, 1), at: $0) } == Array(repeating: .volumeDown, count: 4))
    #expect(run(2) { hand(.pinch, at: $0) }.isEmpty)
}

@Test func swipeFiresOnceAndItsReturnIsIgnored() {
    func there(_ t: Double) -> Double { t < 0.3 ? 0.2 : t < 0.55 ? 0.2 + (t - 0.3) * 2 : 0.7 }
    #expect(run(2) { hand(.openPalm, x: there($0), at: $0) } == [.swipeRight])
    #expect(run(2) { hand(.openPalm, x: 0.9 - there($0), at: $0) } == [.swipeLeft])
    #expect(run(3) { t in hand(.openPalm, x: t < 1.5 ? there(t) : max(0.2, 0.7 - (t - 1.5) * 2), at: t) } == [.swipeRight])
}

@Test func slowOrVerticalOrJumpingMovementIsNotASwipe() {
    #expect(run(2) { hand(.openPalm, x: 0.2 + 0.3 * $0, at: $0) }.isEmpty)
    #expect(run(1) { hand(.openPalm, y: 0.4 + min(0.5, 2 * $0), at: $0) }.isEmpty)
    #expect(run(2) { hand(.openPalm, x: $0 < 1 ? 0.2 : 0.8, at: $0) }.isEmpty)
}

@Test func lowConfidenceAndMissingJointsDoNothing() {
    for p in [Pose.openPalm, .fist, .threeFingers, .pinch] {
        for mode in [Mode.sleeping, .active] {
            #expect(run(3, mode: mode) { hand(p, y: 0.7 - 0.1 * $0, confidence: 0.2, at: $0) }.isEmpty)
        }
    }
    #expect(run(3) { t in var f = hand(.fist, at: t); f.joints[.ringTip] = nil; return f }.isEmpty)
}

@Test func loweredHandDoesNothing() {
    for p in [Pose.fist, .threeFingers] { #expect(run(3) { hand(p, y: 0.95, at: $0) }.isEmpty) }
    #expect(run(3, mode: .sleeping) { hand(.openPalm, y: 0.95, at: $0) }.isEmpty)
}

@Test func unclearPalmDoesNotWake() {
    #expect(run(3, mode: .sleeping) { hand(.openPalm, confidence: 0.7, at: $0) }.isEmpty)
}

@Test func relaxingAfterThreeFingersIsNotAFist() {
    #expect(run(4) { hand($0 < 1.5 ? .threeFingers : .fist, at: $0) } == [.threeFingers])
    #expect(run(5) { hand($0 < 1.5 ? .threeFingers : $0 < 2.5 ? .openPalm : .fist, at: $0) } == [.threeFingers, .fist])
}

@Test func recordingKeepsItsData() throws {
    var r = Recording(script: .fist, aspect: 1)
    for t in stride(from: 0.0, to: 40, by: 1.0 / 30) {
        r.add(hand(t.truncatingRemainder(dividingBy: 4) < 2 ? .fist : nil, at: t + 100), start: 100)
    }
    let copy = try JSONDecoder().decode(Recording.self, from: JSONEncoder().encode(r))
    #expect(copy.score() == Recording.Score(correct: 10))
}

/// Riley's real recordings, once they are in Tests/PalmwaveCoreTests/Recordings.
@Test func realRecordings() throws {
    let dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Recordings")
    let files = ((try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? [])
        .filter { $0.pathExtension == "json" }.sorted { $0.path < $1.path }
    if files.isEmpty { print("NO RECORDINGS YET: real gestures are not tested") }
    for file in files {
        let r = try JSONDecoder().decode(Recording.self, from: Data(contentsOf: file))
        let s = r.score()
        print("RECORDING \(file.lastPathComponent): \(s.correct)/\(r.script.repStarts.count) correct, \(s.doubled) doubled, wrong \(s.wrong.map(\.rawValue)), wrong wakes \(s.wrongWakes)")
        #expect(s.wrongWakes == 0 && s.doubled == 0, "\(file.lastPathComponent)")
        // Desk movement must be perfect. A gesture recording may hold one real slip, such as raising a closed hand.
        #expect(s.wrong.count <= (r.script == .desk ? 0 : 1), "\(file.lastPathComponent)")
        if r.script.expected != nil { #expect(s.correct >= 9, "\(file.lastPathComponent)") }
    }
}
