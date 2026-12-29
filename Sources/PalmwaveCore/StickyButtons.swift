import CoreGraphics
import Foundation

/// Slows the pointer over small things that can be clicked, but only when it is already slow.
/// Then buttons on the way do not get in the way ("sticky targets" in pointing research).
public struct StickyButtons: Sendable {
    /// Averaged pointer speed without the slowing, in points per second.
    private var speed = 0.0
    private var share = 1.0
    public init() {}

    /// The settings for the next camera frame.
    public mutating func adjust(_ settings: PointerSettings, onTarget: Bool) -> PointerSettings {
        let m = min(1, max(0, (speed - Tuning.stickySlowSpeed) / (Tuning.stickyFastSpeed - Tuning.stickySlowSpeed)))
        share = onTarget ? 1 - settings.sticky * (1 - m) : 1
        var s = settings
        s.speed *= share
        return s
    }

    /// Call with the movement that came out of it.
    public mutating func moved(_ d: CGVector, in time: TimeInterval) {
        guard time > 0, time < 0.5 else { speed = 0; return }
        speed += (1 - exp(-time / Tuning.stickySpeedTime)) * (hypot(d.dx, d.dy) / share / time - speed)
    }

    /// Whether an element of this kind (Accessibility role) and size should be sticky.
    /// `canPress`: the app says that it can be pressed. Many web pages and some apps have clickable things of any kind.
    public static func isTarget(role: String, canPress: Bool = false, size: CGSize) -> Bool {
        (roles.contains(role) || canPress && !never.contains(role)) && size.width > 0 && size.height > 0
            && min(size.width, size.height) <= Tuning.stickyMaxHeight && max(size.width, size.height) <= Tuning.stickyMaxWidth
    }
    /// Not every app says that these can be pressed.
    private static let roles: Set<String> = ["AXButton", "AXCheckBox", "AXRadioButton", "AXPopUpButton", "AXMenuButton", "AXLink",
                                             "AXDisclosureTriangle", "AXIncrementor", "AXSlider", "AXDockItem", "AXMenuBarItem",
                                             "AXMenuItem", "AXRow", "AXCell", "AXTab"]
    /// Places to type or scroll, and whole windows.
    private static let never: Set<String> = ["AXTextField", "AXTextArea", "AXScrollBar", "AXScrollArea", "AXWebArea", "AXWindow", "AXApplication"]
}
