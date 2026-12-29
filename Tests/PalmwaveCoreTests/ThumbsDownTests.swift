import CoreGraphics
import Foundation
import Testing
@testable import PalmwaveCore

/// A closed hand from the side: knuckles stacked, wrist beside them, thumb straight down.
private func thumbsDown(x: Double = 0.5, thumb: Double = 1, at t: Double) -> HandFrame {
    var j: [JointName: PalmwaveCore.Joint] = [:]
    func put(_ n: JointName, _ dx: Double, _ dy: Double) { j[n] = PalmwaveCore.Joint(point: CGPoint(x: x + dx, y: 0.5 + dy), confidence: 0.9) }
    put(.wrist, -0.2, 0)
    let rows: [(JointName, JointName, JointName, JointName, Double)] = [
        (.indexMCP, .indexPIP, .indexDIP, .indexTip, 0.05), (.middleMCP, .middlePIP, .middleDIP, .middleTip, 0),
        (.ringMCP, .ringPIP, .ringDIP, .ringTip, -0.04), (.littleMCP, .littlePIP, .littleDIP, .littleTip, -0.08)]
    for (a, b, c, d, y) in rows { put(a, 0, y); put(b, 0.07, y); put(c, 0.05, y + 0.02); put(d, 0.01, y + 0.01) }
    put(.thumbCMC, -0.12, 0.04); put(.thumbMP, -0.05, 0.07); put(.thumbIP, -0.04, 0.07 + 0.06 * thumb); put(.thumbTip, -0.04, 0.07 + 0.12 * thumb)
    return HandFrame(time: t, aspect: 1, joints: j)
}
private func pauses(_ d: inout ThumbsDown, to end: Double, _ make: (Double) -> HandFrame) -> [Double] {
    stride(from: 0, to: end, by: 1.0 / 24).filter { d.process(make($0)) }
}

@Test func holdingThumbsDownPausesOnce() {
    var d = ThumbsDown()
    let fired = pauses(&d, to: 4) { thumbsDown(at: $0) }
    #expect(fired.count == 1 && abs(fired[0] - Tuning.thumbsDownHold) < 0.1 && d.isShowing)
}

@Test func otherHandsDoNotPause() {
    var short = ThumbsDown(), up = ThumbsDown(), moving = ThumbsDown(), fist = ThumbsDown()
    #expect(pauses(&short, to: 3) { $0 < 0.8 ? thumbsDown(at: $0) : hand(nil, at: $0) }.isEmpty && !short.isShowing)
    #expect(pauses(&up, to: 3) { thumbsDown(thumb: -2.5, at: $0) }.isEmpty)
    #expect(pauses(&moving, to: 2) { thumbsDown(x: 0.2 + 0.3 * $0, at: $0) }.isEmpty)
    #expect(pauses(&fist, to: 3) { hand(.fist, at: $0) }.isEmpty && !fist.isShowing)
}

/// Nobody made a thumbs down in these recordings. It must not even seem to show, because that blocks the other gestures.
@Test func realRecordingsNeverPause() throws {
    let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Recordings")
    for name in try FileManager.default.contentsOfDirectory(atPath: folder.path) where name.hasSuffix(".json") && name != "thumbsDown.json" {
        var d = ThumbsDown(), asleep = ThumbsDown(), showing = 0, fired = 0, last = -1.0
        let frames = try JSONDecoder().decode(Recording.self, from: Data(contentsOf: folder.appendingPathComponent(name))).handFrames
        for f in frames {
            if d.process(f) { fired += 1 }
            if d.isShowing { showing += 1 }
            if f.time - last >= 0.095 { last = f.time; if asleep.process(f, sleeping: true) { fired += 1 } }
        }
        print("THUMBS DOWN \(name): showing in \(showing) of \(frames.count) frames, pauses \(fired)")
        #expect(fired == 0, "\(name)")
    }
}
