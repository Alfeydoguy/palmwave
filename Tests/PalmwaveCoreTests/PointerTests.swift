import CoreGraphics
import Foundation
import Testing
@testable import PalmwaveCore

/// The made-up hand with only the index finger out.
private func point(x: Double = 0.5, y: Double = 0.6, confidence: Float = 0.9, at t: Double) -> HandFrame {
    var f = hand(.fist, x: x, y: y, confidence: confidence, at: t)
    f.joints[.indexPIP]!.point.y = y - 0.29
    f.joints[.indexTip]!.point.y = y - 0.39
    return f
}

private func total(_ seconds: Double, engine: inout PointerEngine, from start: Double = 0, _ make: (Double) -> HandFrame) -> CGVector {
    var sum = CGVector.zero
    for t in stride(from: start, to: start + seconds, by: 1.0 / 30) {
        let d = engine.process(make(t), settings: PointerSettings())
        sum.dx += d.dx; sum.dy += d.dy
    }
    return sum
}

@Test func pointerFollowsTheHand() {
    var e = PointerEngine()
    let d = total(1, engine: &e) { point(x: 0.3 + 0.3 * $0, y: 0.7 - 0.2 * $0, at: $0) }
    #expect(d.dx > 100 && d.dy < -60)  // Hand right and up: pointer right and up.
    #expect(e.state == .moving)
}

@Test func fastMovementGoesFurtherThanSlowMovement() {
    var a = PointerEngine(), b = PointerEngine()
    let slow = total(4, engine: &a) { point(x: 0.3 + 0.05 * max(0, $0 - 0.3), at: $0) }
    let fast = total(4, engine: &b) { point(x: 0.3 + min(0.185, 0.8 * max(0, $0 - 0.3)), at: $0) }
    #expect(slow.dx > 60)  // Slow movement is not lost in the dead zone.
    #expect(fast.dx > slow.dx * 1.3)
}

@Test func accelerationOnlyChangesFastMovement() {
    // The hand always moves the same distance, at the given speed in hand sizes per second.
    func distance(_ handSpeed: Double, _ acceleration: Double) -> Double {
        let size = 0.13 / Tuning.knuckleWidth, seconds = 0.4 / (handSpeed * size)
        var e = PointerEngine(), sum = 0.0
        for t in stride(from: 0, to: 0.3 + seconds + 1, by: 1.0 / 30) {
            let x = 0.2 + 0.4 * max(0, min(t - 0.3, seconds)) / seconds
            sum += e.process(point(x: x, at: t), settings: PointerSettings(acceleration: acceleration)).dx
        }
        return sum
    }
    print("ACCELERATION, distance at speeds 0.3, 1, 2, 3, 4:", [0.3, 1, 2, 3, 4].map { Int(distance($0, Tuning.pointerAcceleration)) })
    #expect(abs(distance(4, 0) / distance(0.3, 0) - 1) < 0.05)       // Off: all speeds go equally far.
    #expect(abs(distance(0.3, 1) / distance(0.3, 0) - 1) < 0.02)     // Slow aiming never changes.
    #expect(distance(4, Tuning.pointerAcceleration) > distance(0.3, Tuning.pointerAcceleration) * 3)
    #expect(distance(3, Tuning.pointerAcceleration) > distance(1.5, Tuning.pointerAcceleration) * 1.3)  // Still rising.
}

@Test func tinyShakingDoesNotMoveThePointer() {
    var e = PointerEngine()
    let d = total(3, engine: &e) { point(x: 0.5 + 0.002 * sin($0 * 40), at: $0) }
    #expect(abs(d.dx) < 1 && abs(d.dy) < 1)
}

@Test func fistFreezesAndReleaseDoesNotJump() {
    var e = PointerEngine()
    _ = total(0.5, engine: &e) { point(x: 0.7, at: $0) }
    let moved = total(1, engine: &e, from: 0.5) { hand(.fist, x: 0.7 - 0.4 * ($0 - 0.5), at: $0) }
    #expect(moved == .zero && e.state == .hold && e.isUsingHand)
    let after = total(1, engine: &e, from: 1.5) { point(x: 0.3, at: $0) }
    #expect(after == .zero && e.state == .moving)
}

@Test func openPalmHoldsThePointerAndNeverStartsIt() {
    var e = PointerEngine()
    #expect(total(1, engine: &e) { hand(.openPalm, x: 0.3 + 0.3 * $0, at: $0) } == .zero)
    #expect(e.state == .idle)
    _ = total(0.5, engine: &e, from: 1) { point(x: 0.3, at: $0) }
    #expect(e.state == .moving)
    _ = total(0.2, engine: &e, from: 1.5) { hand(.openPalm, x: 0.3, at: $0) }
    #expect(total(1, engine: &e, from: 1.7) { hand(.openPalm, x: 0.3 + 0.3 * ($0 - 1.7), at: $0) } == .zero)
    #expect(e.state == .hold)
}

@Test func fingerAimedAtTheScreenStillPoints() {
    // The finger looks short: its tip is hardly further from the wrist than its middle joint.
    var e = PointerEngine()
    let d = total(1, engine: &e) { t in
        var f = point(x: 0.3 + 0.3 * t, at: t); f.joints[.indexTip]!.point.y = 0.6 - 0.285; return f }
    #expect(d.dx > 100)
}

@Test func returningHandDoesNotJump() {
    var e = PointerEngine()
    _ = total(0.5, engine: &e) { point(x: 0.2, at: $0) }
    #expect(total(1, engine: &e, from: 0.5) { hand(nil, at: $0) } == .zero)
    #expect(e.state == .idle)
    #expect(total(1, engine: &e, from: 1.5) { point(x: 0.8, at: $0) } == .zero)
    // A short dropout, back in another place.
    #expect(total(0.1, engine: &e, from: 2.5) { hand(nil, at: $0) } == .zero)
    #expect(total(0.5, engine: &e, from: 2.6) { point(x: 0.4, at: $0) } == .zero)
}

@Test func jumpToAnotherHandDoesNotMoveThePointer() {
    var e = PointerEngine()
    #expect(total(1, engine: &e) { point(x: $0 < 0.5 ? 0.2 : 0.8, at: $0) } == .zero)
}

@Test func lowOrUnclearHandDoesNotStartThePointer() {
    var e = PointerEngine()
    #expect(total(1, engine: &e) { point(x: 0.3 + 0.3 * $0, y: 0.98, at: $0) } == .zero)
    #expect(!e.isUsingHand)
    #expect(total(1, engine: &e, from: 1) { point(x: 0.3 * $0, confidence: 0.2, at: $0) } == .zero)
    #expect(!e.isUsingHand)
}

@Test func pointerStaysOnTheDisplays() {
    let one = [CGRect(x: 0, y: 0, width: 1000, height: 800)]
    #expect(Displays.clamp(CGPoint(x: -50, y: 900), to: one) == CGPoint(x: 0, y: 799))
    #expect(Displays.clamp(CGPoint(x: 10.5, y: 20), to: one) == CGPoint(x: 10.5, y: 20))
    // A smaller second display on the right: a point beside it goes to the nearest edge.
    let two = one + [CGRect(x: 1000, y: 0, width: 500, height: 400)]
    #expect(Displays.clamp(CGPoint(x: 1200, y: 100), to: two) == CGPoint(x: 1200, y: 100))
    #expect(Displays.clamp(CGPoint(x: 1010, y: 700), to: two) == CGPoint(x: 999, y: 700))
}

private func recording(_ s: Script) throws -> Recording {
    let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Recordings/\(s.rawValue).json")
    return try JSONDecoder().decode(Recording.self, from: Data(contentsOf: url))
}

/// Riley's real still hand from the wake recording, with three fingers curled by the test.
@Test func realStillHandHoldsThePointer() throws {
    let frames = try recording(.wake).handFrames
    var drifts: [Double] = []
    for start in Script.wake.repStarts {
        var e = PointerEngine(), p = CGPoint.zero, far = 0.0
        for var f in frames where f.time > start + 1 && f.time < start + 1.9 {
            f.joints[.middleTip] = f.joints[.middleMCP]; f.joints[.ringTip] = f.joints[.ringMCP]; f.joints[.littleTip] = f.joints[.littleMCP]
            let d = e.process(f, settings: PointerSettings())
            p.x += d.dx; p.y += d.dy; far = max(far, hypot(p.x, p.y))
        }
        #expect(e.state == .moving)
        drifts.append(far)
    }
    print("STILL HAND drift in points:", drifts.map { ($0 * 10).rounded() / 10 })
    #expect(drifts.sorted()[drifts.count / 2] < 6)
}

@Test func realFistsStopThePointerAndNeverMoveIt() throws {
    for start in Script.fist.repStarts {
        var e = PointerEngine()
        for t in [-0.1, -0.067, -0.033] { _ = e.process(point(at: start + 0.5 + t), settings: PointerSettings()) }
        #expect(e.state == .moving)
        for f in try recording(.fist).handFrames where f.time > start + 0.5 && f.time < start + 2 && HandMeasure(f)?.isFist == true {
            #expect(e.process(f, settings: PointerSettings()) == .zero)
        }
        #expect(e.state != .moving)
    }
}

/// Riley pointing at the screen, which makes the hand look half as long to the camera.
@Test func realPointingIsRecognized() throws {
    let r = try recording(.point)
    let p = r.pointing()
    print("REAL POINTING seen \(Int(p.share * 100))%, lost \(p.losses) times")
    #expect(p.share >= 0.95 && p.losses <= 1)
    // Repetitions 5, 7 and 9: the hand was really still.
    for start in [16.0, 24, 32] {
        var e = PointerEngine(), at = CGPoint.zero, far = 0.0
        for f in r.handFrames where f.time > start + 1 && f.time < start + 2 {
            let d = e.process(f, settings: PointerSettings())
            at.x += d.dx; at.y += d.dy; far = max(far, hypot(at.x, at.y))
        }
        #expect(e.state == .moving && far < 12)
    }
}

@Test func normalDeskMovementRarelySteers() throws {
    var e = PointerEngine(), steering = 0
    let frames = try recording(.desk).handFrames
    for f in frames { _ = e.process(f, settings: PointerSettings()); if e.state == .moving { steering += 1 } }
    #expect(Double(steering) / Double(frames.count) < 0.02)
}

/// Closing the hand drags the fingertip down. The pointer must end up where it was just before.
@Test func lettingGoPutsThePointerBack() throws {
    var e = PointerEngine(), at = CGPoint.zero, log: [(time: Double, at: CGPoint)] = [], releases = 0
    for f in try recording(.point).handFrames {
        let was = e.state, d = e.process(f, settings: PointerSettings(followsFinger: true))
        at.x += d.dx; at.y += d.dy
        if was == .moving, e.state == .hold, let before = log.last(where: { $0.time < f.time - Tuning.pointerRewind }) {
            releases += 1
            let off = hypot(at.x - before.at.x, at.y - before.at.y)
            print("LET GO at \(f.time): \(Int(off)) points from 0.2 s before")
            #expect(off < 1)
        }
        log.append((f.time, at))
    }
    #expect(releases >= 10)
}

@Test func onlyTheChosenPartOfTheHandSteers() {
    // The knuckles stay still and only the end of the finger moves sideways.
    func distance(finger: Bool) -> Double {
        var e = PointerEngine(), sum = 0.0
        for t in stride(from: 0.0, to: 1.5, by: 1.0 / 30) {
            var f = point(at: t)
            for n in [JointName.indexTip, .indexDIP] { f.joints[n]!.point.x += 0.1 * min(1, max(0, t - 0.3)) }
            sum += e.process(f, settings: PointerSettings(followsFinger: finger)).dx
        }
        return sum
    }
    #expect(distance(finger: true) > 50)
    #expect(distance(finger: false) == 0)
}

@Test func glideIsEvenAndLosesNothing() {
    var g = Glide(), sum = 0.0, steps: [Double] = []
    var next = 0.0
    for i in 0..<120 {  // One second in 120 steps, with a new movement of 10 points every 40 ms.
        let t = Double(i) / 120
        if t >= next, t < 0.8 { g.add(CGVector(dx: 10, dy: 0), at: t, over: 0.04); next += 0.04 }
        let d = g.step(at: t).dx
        sum += d
        if t > 0.1, t < 0.7 { steps.append(d) }
    }
    #expect(abs(sum - 200) < 0.001 && g.isDone)
    #expect(steps.max()! < 5)  // Never the whole 10 points in one hop.
}

/// The hand must not leave the camera picture to cross the screen (1470 points wide on Riley's Mac).
@Test func smallFingerMovementCrossesTheScreen() throws {
    // Riley's real still hand, moved across 30% of the picture in half a second.
    var e = PointerEngine(), sum = 0.0
    for var f in try recording(.point).handFrames where f.time > 32.9 && f.time < 34 {
        let share = 0.3 * min(1, max(0, (f.time - 33.2) / 0.5))
        for n in f.joints.keys { f.joints[n]!.point.x += share }
        sum += e.process(f, settings: PointerSettings()).dx
    }
    print("CROSSING: \(Int(sum)) points")
    #expect(sum > 1470)
}
