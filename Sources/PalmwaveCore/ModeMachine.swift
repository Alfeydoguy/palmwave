import Foundation

public enum Mode: String, Sendable { case paused, sleeping, active }

public enum PauseReason: String, CaseIterable, Sendable {
    case manual, screenLocked, systemSleep, cameraNotAllowed, microphone
}

/// Paused, Sleeping and Active. No camera code, so tests can drive it with made-up times.
/// The app is paused while at least one reason remains. That is why unlocking the screen
/// can never undo a manual pause.
public struct ModeMachine: Sendable {
    public private(set) var reasons: Set<PauseReason> = []
    private var awake = false
    private var lastHand: TimeInterval = 0

    public init() {}

    public var mode: Mode { !reasons.isEmpty ? .paused : awake ? .active : .sleeping }

    public mutating func pause(_ reason: PauseReason) { reasons.insert(reason); awake = false }
    public mutating func clear(_ reason: PauseReason) { reasons.remove(reason) }

    public mutating func toggleManualPause() {
        if reasons.contains(.manual) { clear(.manual) } else { pause(.manual) }
    }

    public mutating func wake(at now: TimeInterval) {
        guard mode == .sleeping else { return }
        awake = true
        lastHand = now
    }

    /// Call for each camera frame, and on a timer in case frames stop.
    public mutating func update(handVisible: Bool, at now: TimeInterval) {
        guard mode == .active else { return }
        if handVisible { lastHand = now }
        if now - lastHand >= Tuning.noHandTimeout { awake = false }
    }

    public func secondsUntilSleep(at now: TimeInterval) -> TimeInterval? {
        mode == .active ? max(0, Tuning.noHandTimeout - (now - lastHand)) : nil
    }
}
