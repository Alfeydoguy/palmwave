/// What a gesture does to the Mac.
public enum Action: String, CaseIterable, Sendable {
    case playPause, nextTrack, volumeUp, volumeDown, desktopLeft, desktopRight

    /// Nil for wake, which only changes Palmwave itself.
    public init?(_ gesture: HandGesture) {
        switch gesture {
        case .wake: return nil
        case .fist: self = .playPause
        case .threeFingers: self = .nextTrack
        case .volumeUp: self = .volumeUp
        case .volumeDown: self = .volumeDown
        // Like a trackpad: swiping left pulls in the desktop on the right.
        case .swipeLeft: self = .desktopRight
        case .swipeRight: self = .desktopLeft
        }
    }
}
