import CoreGraphics
import Foundation
import Testing
@testable import PalmwaveCore

/// A pointing hand. `gap` is the distance from thumb tip to index tip in knuckle widths; nil hides the thumb.
private func pointing(gap: Double?, x: Double = 0.5, dip: Double = 0, at t: Double) -> HandFrame {
    var f = hand(.fist, x: x, at: t)
    f.joints[.indexPIP]!.point = CGPoint(x: x - 0.05, y: 0.31)
    f.joints[.indexDIP]!.point = CGPoint(x: x - 0.05, y: 0.26 + dip)
    f.joints[.indexTip]!.point = CGPoint(x: x - 0.05, y: 0.21 + dip)
    f.joints[.thumbTip] = gap.map { Joint(point: CGPoint(x: x - 0.05 - $0 * 0.13, y: 0.21 + dip), confidence: 0.9) }
    return f
}

/// Runs the frames and returns the button events with their times, and the total movement.
private func run(_ e: inout PointerEngine, to end: Double, from start: Double = 0, _ make: (Double) -> HandFrame)
    -> (events: [(PointerEngine.Button, Double)], move: CGVector) {
    var events: [(PointerEngine.Button, Double)] = [], sum = CGVector.zero
    for t in stride(from: start, to: end, by: 1.0 / 30) {
        let d = e.process(make(t), settings: PointerSettings())
        sum.dx += d.dx; sum.dy += d.dy
        if let b = e.button { events.append((b, t)) }
    }
    return (events, sum)
}

@Test func onePinchIsOneDownAndOneUp() {
    var e = PointerEngine()
    let r = run(&e, to: 3) { pointing(gap: $0 > 1 && $0 < 1.2 ? 0.1 : 1, at: $0) }
    #expect(r.events.map(\.0) == [.down, .up])
}

@Test func twoQuickPinchesAreTwoClicksInOnePlace() {
    var e = PointerEngine()
    let r = run(&e, to: 2) { t in
        let pinched = (t > 1 && t < 1.12) || (t > 1.25 && t < 1.37)
        return pointing(gap: pinched ? 0.1 : 1, dip: pinched ? 0.04 : 0, at: t)
    }
    #expect(r.events.map(\.0) == [.down, .up, .down, .up])
    #expect(r.events[2].1 - r.events[0].1 < 0.4)
    #expect(hypot(r.move.dx, r.move.dy) < 1)
    var c = ClickCounter()
    #expect([0, 0.3, 2].map { c.press(at: .zero, time: $0, interval: 0.5) } == [1, 2, 1])
    #expect(c.press(at: CGPoint(x: 50, y: 0), time: 2.2, interval: 0.5) == 1)
}

@Test func closingTheFingersDoesNotMoveTheClick() {
    // The fingertip drops while the fingers close over 0.2 s.
    var e = PointerEngine(), at = CGVector.zero, atPress: CGVector?
    for t in stride(from: 0.0, to: 2, by: 1.0 / 30) {
        let c = min(1, max(0, (t - 1) / 0.2))
        let d = e.process(pointing(gap: 1 - 0.9 * c, dip: 0.06 * c, at: t), settings: PointerSettings())
        at.dx += d.dx; at.dy += d.dy
        if e.button == .down { atPress = at }
    }
    #expect(atPress != nil && hypot(atPress!.dx, atPress!.dy) < 12)
}

@Test func aHalfClosedPinchDoesNotFlicker() {
    var e = PointerEngine()
    let r = run(&e, to: 3) { pointing(gap: $0 < 1 ? 1 : $0 < 1.2 ? 0.1 : 0.29 + 0.04 * sin($0 * 40), at: $0) }
    #expect(r.events.map(\.0) == [.down])
}

@Test func smallMovementWhilePinchedDoesNotDrag() {
    var e = PointerEngine()
    _ = run(&e, to: 1.2) { pointing(gap: $0 > 1 ? 0.1 : 1, at: $0) }
    #expect(run(&e, to: 2, from: 1.2) { pointing(gap: 0.1, x: 0.5 + 0.015 * sin($0 * 9), at: $0) }.move == .zero)
    #expect(e.isPinching && !e.isDragging)
}

@Test func movingWhilePinchedDragsAndDropsInPlace() {
    var e = PointerEngine()
    _ = run(&e, to: 1.2) { pointing(gap: $0 > 1 ? 0.1 : 1, at: $0) }
    // A loss of 0.1 s in the middle must not drop it.
    let drag = run(&e, to: 2.2, from: 1.2) { t in t > 1.6 && t < 1.7 ? hand(nil, at: t) : pointing(gap: 0.1, x: 0.5 + 0.2 * (t - 1.2), at: t) }
    #expect(e.isDragging && drag.events.isEmpty && drag.move.dx > 200)
    _ = run(&e, to: 2.6, from: 2.2) { pointing(gap: 0.1, x: 0.7, at: $0) }
    let drop = run(&e, to: 3, from: 2.6) { pointing(gap: 1, x: 0.7, dip: 0.03, at: $0) }
    #expect(drop.events.map(\.0) == [.up] && hypot(drop.move.dx, drop.move.dy) < 3)
    #expect(!e.isDragging && !e.isPinching)
}

@Test func losingTheHandWhileDraggingDropsIt() {
    var e = PointerEngine()
    _ = run(&e, to: 1.2) { pointing(gap: $0 > 1 ? 0.1 : 1, at: $0) }
    _ = run(&e, to: 1.8, from: 1.2) { pointing(gap: 0.1, x: 0.5 + 0.2 * ($0 - 1.2), at: $0) }
    #expect(e.isDragging)
    let r = run(&e, to: 3, from: 1.8) { hand(nil, at: $0) }
    #expect(r.events.map(\.0) == [.up] && r.events[0].1 < 1.8 + Tuning.clickLost + 0.07 && r.move == .zero)
}

/// Riley was only clicking here, so nothing may be dragged.
@Test(arguments: ["click", "click2", "click3"])
func realClicksDoNotBecomeDrags(_ name: String) throws {
    let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Recordings/\(name).json")
    var e = PointerEngine(), drags: [Double] = [], was = false
    for f in try JSONDecoder().decode(Recording.self, from: Data(contentsOf: url)).handFrames {
        _ = e.process(f, settings: PointerSettings())
        if e.isDragging && !was { drags.append(f.time) }
        was = e.isDragging
    }
    print("DRAGS \(name): \(drags)")
    #expect(drags.isEmpty)
}

@Test func aShortLossKeepsTheButtonAndALongLossReleasesIt() {
    for (gone, events) in [(0.1, [PointerEngine.Button.down]), (0.5, [.down, .up])] {
        var e = PointerEngine()
        let r = run(&e, to: 2) { t in
            if t > 1.3 && t < 1.3 + gone { return hand(nil, at: t) }
            return pointing(gap: t > 1 ? 0.1 : 1, at: t)
        }
        #expect(r.events.map(\.0) == events)
        if let up = r.events.dropFirst().first { #expect(up.1 < 1.3 + Tuning.clickLost + 0.08) }
    }
}

@Test func aFistOrAPinchWithoutPointingDoesNotClick() {
    var a = PointerEngine(), b = PointerEngine()
    #expect(run(&a, to: 3) { $0 < 1 ? pointing(gap: 1, at: $0) : hand(.fist, at: $0) }.events.isEmpty)
    #expect(run(&b, to: 3) { pointing(gap: 0.1, at: $0) }.events.isEmpty)
}

/// None of these recordings contains a click.
@Test(arguments: [Script.point, .fist, .wake, .threeFingers, .volumeUp, .volumeDown, .swipeLeft, .swipeRight, .desk])
func realRecordingsHaveNoFalseClicks(_ script: Script) throws {
    let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Recordings/\(script.rawValue).json")
    let r = try JSONDecoder().decode(Recording.self, from: Data(contentsOf: url))
    var e = PointerEngine(), times: [Double] = []
    for f in r.handFrames { _ = e.process(f, settings: PointerSettings()); if let b = e.button, b != .up { times.append(f.time) } }
    if !times.isEmpty { print("FALSE CLICKS \(script.rawValue): \(times)") }
    #expect(times.isEmpty)
}

/// Riley's real thumb and index pinches (from the volume recordings), right after pointing. Each must click exactly once.
@Test(arguments: [Script.volumeUp, .volumeDown])
func realPinchesClickOnce(_ script: Script) throws {
    let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Recordings/\(script.rawValue).json")
    let frames = try JSONDecoder().decode(Recording.self, from: Data(contentsOf: url)).handFrames
    var counts: [Int] = []
    for start in script.repStarts {
        let rep = frames.filter { $0.time >= start && $0.time < start + 2 }
        guard let touch = rep.firstIndex(where: { (PointingHand($0)?.pinch ?? 1) < Tuning.clickStart }) else { counts.append(0); continue }
        var e = PointerEngine(), downs = 0
        for i in (1...8).reversed() { _ = e.process(pointing(gap: 1, at: rep[touch].time - Double(i) / 30), settings: PointerSettings()) }
        for f in rep[touch...] { _ = e.process(f, settings: PointerSettings()); if let b = e.button, b != .up { downs += 1 } }
        counts.append(downs)
    }
    print("REAL PINCHES \(script.rawValue): clicks per pinch \(counts)")
    #expect(counts.filter { $0 == 1 }.count >= 9)
}

@Test func aVeryQuickTapClicks() {
    // The tips touch for only one or two camera frames.
    var e = PointerEngine()
    #expect(run(&e, to: 2) { pointing(gap: $0 > 1 && $0 < 1.05 ? 0.1 : 1, at: $0) }.events.map(\.0) == [.down, .up])
}

/// Riley pointing and pinching once per repetition, with a fist after every second one.
@Test(arguments: [("click", 1), ("click2", 0), ("click3", 0)])
func realClicksAreRecognized(_ name: String, extra: Int) throws {
    let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Recordings/\(name).json")
    let c = try JSONDecoder().decode(Recording.self, from: Data(contentsOf: url)).clicks()
    print("REAL CLICKS \(name) per repetition \(c.perRep), others \(c.extra)")
    #expect(c.perRep.filter { $0 == 1 }.count >= 9)
    #expect(c.extra <= extra)  // In the first one, Riley pinched one extra time after repetition 2.
}

@Test func aTapThatLooksLikeAFistClicksButAFistDoesNot() {
    // The fingertips are bunched, so only time and movement tell them apart.
    func bunched(_ x: Double, _ t: Double) -> HandFrame {
        var f = hand(.fist, x: x, at: t)
        f.joints[.indexTip]!.point = CGPoint(x: x - 0.02, y: 0.42)
        f.joints[.thumbTip]!.point = CGPoint(x: x - 0.03, y: 0.42)
        return f
    }
    func events(closed: Double, move: Double) -> [PointerEngine.Button] {
        var e = PointerEngine()
        return run(&e, to: 3) { t in
            let x = 0.4 + move * min(1, max(0, (t - 1) / closed))
            return t > 1 && t < 1 + closed ? bunched(x, t) : pointing(gap: 1, x: x, at: t)
        }.events.map(\.0)
    }
    #expect(events(closed: 0.3, move: 0) == [.tap])
    #expect(events(closed: 1, move: 0).isEmpty)
    #expect(events(closed: 0.4, move: 0.15).isEmpty)
}

@Test func aHiddenIndexKnuckleDoesNotLoseTheHand() {
    var e = PointerEngine()
    let r = run(&e, to: 2) { t in
        var f = pointing(gap: t > 1 && t < 1.2 ? 0.1 : 1, at: t)
        if t > 0.5 { f.joints[.indexMCP] = nil }
        return f
    }
    #expect(e.state == .moving && r.events.map(\.0) == [.down, .up])
}

@Test func pointingResumesLowAfterAFist() {
    var e = PointerEngine()
    func at(_ y: Double, _ f: HandFrame) -> HandFrame { var f = f; for n in f.joints.keys { f.joints[n]!.point.y += y }; return f }
    _ = run(&e, to: 1) { pointing(gap: 1, at: $0) }
    _ = run(&e, to: 2.5, from: 1) { hand(.fist, at: $0) }
    #expect(e.state == .hold)
    _ = run(&e, to: 3, from: 2.5) { at(0.4, pointing(gap: 1, at: $0)) }  // Knuckles at 0.8.
    #expect(e.state == .moving)
}

/// Pointing with index and middle finger.
private func two(gap: Double, at t: Double) -> HandFrame {
    var f = pointing(gap: gap, at: t)
    f.joints[.middlePIP]!.point = CGPoint(x: 0.5, y: 0.31)
    f.joints[.middleTip]!.point = CGPoint(x: 0.5, y: 0.21)
    return f
}

@Test func twoFingersMoveThePointerAndRightClick() {
    var e = PointerEngine()
    let r = run(&e, to: 2.5) { two(gap: $0 > 1 && $0 < 1.25 ? 0.1 : 1, at: $0) }
    #expect(r.events.map(\.0) == [.right] && e.state == .moving)
    // One finger afterwards is a left click again.
    #expect(run(&e, to: 5, from: 2.5) { pointing(gap: $0 > 4 && $0 < 4.2 ? 0.1 : 1, at: $0) }.events.map(\.0) == [.down, .up])
}

@Test func aFistAfterTwoFingersOrAnUnclearHandDoesNotClick() {
    var a = PointerEngine(), b = PointerEngine()
    #expect(run(&a, to: 4) { t in t > 1 && t < 2.5 ? hand(.fist, at: t) : two(gap: 1, at: t) }.events.isEmpty)
    // The middle finger comes up at the very last moment.
    #expect(run(&b, to: 3) { t in
        t < 0.92 ? pointing(gap: 1, at: t) : two(gap: t > 1 && t < 1.2 ? 0.1 : 1, at: t) }.events.isEmpty)
}

/// Every click in these recordings was made with one finger.
@Test(arguments: ["click", "click2", "click3"])
func realLeftClicksNeverBecomeRightClicks(_ name: String) throws {
    let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Recordings/\(name).json")
    var e = PointerEngine(), right = 0
    for f in try JSONDecoder().decode(Recording.self, from: Data(contentsOf: url)).handFrames {
        _ = e.process(f, settings: PointerSettings())
        if e.button == .right { right += 1 }
    }
    #expect(right == 0)
}

/// Two-finger right clicks, with one-finger clicks in every second pause.
@Test func realRightClicksAreRecognized() throws {
    let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Recordings/rightClick.json")
    let c = try JSONDecoder().decode(Recording.self, from: Data(contentsOf: url)).rightClicks()
    print("REAL RIGHT CLICKS \(c)")
    // In repetition 1 the hand was still open from waking the app.
    #expect(c.perRep.dropFirst().allSatisfy { $0 == 1 })
    #expect(c.left == [1, 0, 1, 0, 1, 0, 1, 0, 1, 0])
    // In the pause of repetition 9, Riley closed the hand straight from two fingers.
    #expect(c.mixedUp <= 1)
}

@Test func aThumbHiddenDuringThePinchStillClicks() {
    var e = PointerEngine(), fist = PointerEngine()
    func hidden(_ t: Double, until end: Double) -> HandFrame {
        guard t > 1, t < end else { return pointing(gap: 1, at: t) }
        var f = hand(.fist, at: t); f.joints[.thumbTip] = nil
        return f
    }
    #expect(run(&e, to: 2) { hidden($0, until: 1.3) }.events.map(\.0) == [.tap])
    // Held longer, it is a fist.
    #expect(run(&fist, to: 4) { hidden($0, until: 2.5) }.events.isEmpty)
}

/// A German "three": like two fingers, with a straight thumb pointing outward.
private func three(at t: Double, thumb: Double = 0.8, x: Double = 0) -> HandFrame {
    var f = two(gap: 1, at: t)
    let a = f.joints[.indexMCP]!.point, b = f.joints[.littleMCP]!.point
    let width = hypot((a.x - b.x) * f.aspect, a.y - b.y)
    f.joints[.thumbTip]!.point = CGPoint(x: a.x + (a.x < b.x ? -1 : 1) * thumb * width / f.aspect, y: a.y)
    f.joints[.thumbMP] = PalmwaveCore.Joint(point: CGPoint(x: a.x, y: a.y + 0.4 * width), confidence: 0.9)
    for n in f.joints.keys { f.joints[n]!.point.x += x }
    return f
}

private func switches(_ d: inout ModeSwitch, to end: Double, from: Double = 0, _ frame: (Double) -> HandFrame) -> [Double] {
    stride(from: from, to: end, by: 1.0 / 24).filter { d.process(frame($0)) }
}

@Test func holdingThreeSwitchesOnceUntilReleased() {
    var d = ModeSwitch()
    let first = switches(&d, to: 3) { three(at: $0) }
    #expect(first.count == 1 && first[0] >= Tuning.switchHold && first[0] < Tuning.switchHold + 0.1)
    #expect(d.isDone)
    #expect(switches(&d, to: 4, from: 3) { hand(.fist, at: $0) }.isEmpty && !d.isDone)
    #expect(switches(&d, to: 5.5, from: 4) { three(at: $0) }.count == 1)
}

@Test func shortMovingOrThumbInDoesNotSwitch() {
    var a = ModeSwitch(), b = ModeSwitch(), c = ModeSwitch()
    #expect(switches(&a, to: 2) { $0 < 0.9 ? three(at: $0) : hand(.fist, at: $0) }.isEmpty)
    #expect(switches(&b, to: 3) { three(at: $0, x: 0.12 * sin($0 * 6)) }.isEmpty)
    #expect(switches(&c, to: 3) { three(at: $0, thumb: 0.3) }.isEmpty)
}

@Test func theFistAfterASwitchDoesNotPlayOrPause() {
    var e = GestureEngine(fistWaits: true), plain = GestureEngine()
    var fired: [HandGesture] = [], normal: [HandGesture] = []
    for t in stride(from: 0, to: 2, by: 1.0 / 24) {
        fired += e.process(hand(.fist, at: t), mode: .active); normal += plain.process(hand(.fist, at: t), mode: .active)
    }
    #expect(fired.isEmpty && normal == [.fist])
    for t in stride(from: 2, to: 3, by: 1.0 / 24) { fired += e.process(hand(.openPalm, at: t), mode: .active) }
    for t in stride(from: 3, to: 4, by: 1.0 / 24) { fired += e.process(hand(.fist, at: t), mode: .active) }
    #expect(fired == [.fist])
}

/// None of these recordings contains the pose, not even five minutes at the desk.
@Test func realRecordingsNeverSwitchTheMode() throws {
    let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Recordings")
    for name in ["desk", "fist", "wake", "threeFingers", "volumeUp", "volumeDown", "swipeLeft", "swipeRight", "point", "click", "click2", "click3", "rightClick"] {
        let r = try JSONDecoder().decode(Recording.self, from: Data(contentsOf: folder.appendingPathComponent("\(name).json")))
        var d = ModeSwitch(), asleep = ModeSwitch(), last = -1.0
        #expect(r.handFrames.filter { d.process($0) }.isEmpty, "\(name)")
        // Sleeping checks only about 10 frames per second.
        #expect(r.handFrames.filter { f in
            guard f.time - last >= 1 / Tuning.sleepingFPS - 0.015 else { return false }
            last = f.time
            return asleep.process(f, sleeping: true)
        }.isEmpty, "\(name), sleeping")
    }
}

@Test func whileSleepingThreeSurvivesMissedFrames() {
    var d = ModeSwitch(), short = ModeSwitch(), fired: [Double] = [], early = 0
    for i in 0..<30 {
        let t = Double(i) / 10
        if d.process(i == 5 || i == 6 ? hand(nil, at: t) : three(at: t), sleeping: true) { fired.append(t) }
        if short.process(t < 0.8 ? three(at: t) : hand(.openPalm, at: t), sleeping: true) { early += 1 }
    }
    #expect(fired.count == 1 && fired[0] >= Tuning.switchHold - 0.001 && fired[0] < 1.25)
    #expect(early == 0)
}

@Test func realModeSwitchesAreRecognized() throws {
    let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Recordings/switchMode.json")
    let r = try JSONDecoder().decode(Recording.self, from: Data(contentsOf: url))
    var asleep = ModeSwitch(), last = -1.0
    let sleeping = r.handFrames.filter { f in
        guard f.time - last >= 1 / Tuning.sleepingFPS - 0.015 else { return false }
        last = f.time
        return asleep.process(f, sleeping: true)
    }.count
    print("REAL MODE SWITCHES \(r.switches()), sleeping \(sleeping)")
    #expect(r.switches().perRep.allSatisfy { $0 == 1 } && r.switches().extra == 0 && sleeping == 10)
}

/// Moves the whole hand sideways.
private func shifted(_ f: HandFrame, _ x: Double) -> HandFrame {
    var f = f
    for n in f.joints.keys { f.joints[n]!.point.x += x }
    return f
}

@Test func holdingTwoFingersHoldsAndDragsTheRightButton() {
    var e = PointerEngine()
    let press = run(&e, to: 2) { two(gap: $0 > 1 ? 0.1 : 1, at: $0) }
    #expect(press.events.map(\.0) == [.rightDown] && press.events[0].1 < 1 + Tuning.rightHold + 0.1 && e.isPinching)
    // Also with the thumb hidden for a while.
    let drag = run(&e, to: 3, from: 2) { t in
        var f = shifted(two(gap: 0.1, at: t), 0.2 * (t - 2))
        if t > 2.3 && t < 2.8 { f.joints[.thumbTip] = nil }
        return f
    }
    #expect(e.isDragging && drag.events.isEmpty && drag.move.dx > 200)
    #expect(run(&e, to: 3.5, from: 3) { shifted(two(gap: 1, at: $0), 0.2) }.events.map(\.0) == [.up])
}

@Test func movingAPinchDragsRightWithoutWaiting() {
    var e = PointerEngine()
    let r = run(&e, to: 1.5) { t in shifted(two(gap: t > 1 ? 0.1 : 1, at: t), max(0, t - 1) * 0.3) }
    #expect(r.events.map(\.0) == [.rightDown] && r.events[0].1 < 1 + Tuning.rightHold - 0.1 && e.isDragging)
}

@Test func losingTheHandReleasesTheRightButton() {
    var e = PointerEngine()
    _ = run(&e, to: 2) { two(gap: $0 > 1 ? 0.1 : 1, at: $0) }
    #expect(e.isPinching)
    let r = run(&e, to: 3, from: 2) { hand(nil, at: $0) }
    #expect(r.events.map(\.0) == [.up] && r.events[0].1 < 2 + Tuning.clickLost + 0.07)
}

@Test func aHiddenThumbCannotHoldAButtonForever() {
    var e = PointerEngine()
    _ = run(&e, to: 2) { two(gap: $0 > 1 ? 0.1 : 1, at: $0) }
    let r = run(&e, to: 6, from: 2) { t in var f = two(gap: 0.1, at: t); f.joints[.thumbTip] = nil; return f }
    #expect(r.events.map(\.0) == [.up] && r.events[0].1 < 2 + Tuning.hiddenTime + Tuning.clickLost + 0.1)
}

@Test func aMovingFistAfterTwoFingersDoesNotDrag() {
    var e = PointerEngine()
    #expect(run(&e, to: 4) { t in t > 1 && t < 3 ? shifted(hand(.fist, at: t), 0.1 * (t - 1)) : two(gap: 1, at: t) }.events.isEmpty)
}

/// Nobody held the right button in these recordings.
@Test func realRecordingsNeverHoldTheRightButton() throws {
    let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Recordings")
    for name in try FileManager.default.contentsOfDirectory(atPath: folder.path) where name.hasSuffix(".json") && name != "rightDrag.json" {
        var e = PointerEngine(), held: [Double] = []
        for f in try JSONDecoder().decode(Recording.self, from: Data(contentsOf: folder.appendingPathComponent(name))).handFrames {
            _ = e.process(f, settings: PointerSettings())
            if e.button == .rightDown { held.append(f.time) }
        }
        if !held.isEmpty { print("RIGHT HOLD in \(name): \(held)") }
        #expect(held.isEmpty, "\(name)")
    }
}
