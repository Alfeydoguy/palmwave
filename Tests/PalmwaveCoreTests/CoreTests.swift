import CoreGraphics
import Testing
@testable import PalmwaveCore

@Test func visionPointIsMirroredAndFlipped() {
    // Vision: near the camera's left edge and near the bottom.
    let p = Coordinates.fromVision(CGPoint(x: 0.1, y: 0.2))
    #expect(abs(p.x - 0.9) < 1e-9 && abs(p.y - 0.8) < 1e-9)
    let d = Coordinates.toCaptureDevice(p)
    #expect(abs(d.x - 0.1) < 1e-9 && abs(d.y - 0.8) < 1e-9)
}

@Test func lowConfidenceOrMissingJointsAreNotAHand() {
    let good = Joint(point: .zero, confidence: 0.3), bad = Joint(point: .zero, confidence: 0.29)
    #expect(HandFrame(time: 0, aspect: 1, joints: [.wrist: good, .middleMCP: good]).hasHand)
    #expect(!HandFrame(time: 0, aspect: 1, joints: [.wrist: good, .middleMCP: bad]).hasHand)
    #expect(!HandFrame(time: 0, aspect: 1, joints: [.wrist: good]).hasHand)
}

@Test func startsSleepingAndWakes() {
    var m = ModeMachine()
    #expect(m.mode == .sleeping)
    m.wake(at: 5)
    #expect(m.mode == .active)
}

@Test func sleepsAfterTenSecondsWithoutAHand() {
    var m = ModeMachine()
    m.wake(at: 0)
    m.update(handVisible: true, at: 4)
    m.update(handVisible: false, at: 13.9)
    #expect(m.mode == .active)
    m.update(handVisible: false, at: 14)
    #expect(m.mode == .sleeping)
}

@Test(arguments: PauseReason.allCases) func everyReasonPausesFromActiveAndResumesToSleeping(_ r: PauseReason) {
    var m = ModeMachine()
    m.wake(at: 0)
    m.pause(r)
    #expect(m.mode == .paused)
    m.wake(at: 1)
    #expect(m.mode == .paused)
    m.clear(r)
    #expect(m.mode == .sleeping)
}

@Test func unlockAndSystemWakeNeverUndoAManualPause() {
    var m = ModeMachine()
    m.toggleManualPause()
    m.pause(.systemSleep); m.pause(.screenLocked)
    m.clear(.systemSleep); m.clear(.screenLocked)
    #expect(m.mode == .paused)
    m.toggleManualPause()
    #expect(m.mode == .sleeping)
}

@Test func systemWakeStaysPausedWhileLocked() {
    var m = ModeMachine()
    m.pause(.screenLocked); m.pause(.systemSleep)
    m.clear(.systemSleep)
    #expect(m.mode == .paused)
}

@Test func everyGestureExceptWakeHasItsOwnAction() {
    #expect(Action(.wake) == nil)
    #expect(Set(HandGesture.allCases.compactMap(Action.init)) == Set(Action.allCases))
    #expect(Action(.swipeLeft) == .desktopRight)
}

@Test func endOfACallNeverUndoesAManualPause() {
    var m = ModeMachine()
    m.pause(.microphone); m.toggleManualPause(); m.clear(.microphone)
    #expect(m.mode == .paused)
}
