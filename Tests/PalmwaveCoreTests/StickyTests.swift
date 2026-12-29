import CoreGraphics
import Foundation
import Testing
@testable import PalmwaveCore

/// The speed that is left after moving at this many points per second.
private func share(at speed: Double, onTarget: Bool = true, sticky: Double = Tuning.sticky) -> Double {
    var s = StickyButtons(), settings = PointerSettings(sticky: sticky)
    settings.speed = 1
    var left = 1.0
    for _ in 0..<60 {
        left = s.adjust(settings, onTarget: onTarget).speed
        s.moved(CGVector(dx: speed * left / 30, dy: 0), in: 1.0 / 30)
    }
    return left
}

@Test func onlyASlowPointerSticksToButtons() {
    #expect(abs(share(at: 500) - (1 - Tuning.sticky)) < 0.01)
    #expect(share(at: 2400) == 1)
    #expect(share(at: 1300) > share(at: 500) && share(at: 1300) < 1)
    #expect(share(at: 100, onTarget: false) == 1 && share(at: 100, sticky: 0) == 1)
}

@Test func onlySmallClickableThingsAreSticky() {
    #expect(StickyButtons.isTarget(role: "AXButton", size: CGSize(width: 14, height: 14)))
    #expect(StickyButtons.isTarget(role: "AXLink", size: CGSize(width: 200, height: 18)))
    #expect(StickyButtons.isTarget(role: "AXLink", size: CGSize(width: 420, height: 30)))  // A row in a sidebar.
    #expect(!StickyButtons.isTarget(role: "AXButton", size: CGSize(width: 400, height: 300)))
    #expect(StickyButtons.isTarget(role: "AXCheckBox", size: CGSize(width: 800, height: 70)))  // A big answer on a web page.
    #expect(StickyButtons.isTarget(role: "AXGroup", canPress: true, size: CGSize(width: 90, height: 30)))
    #expect(!StickyButtons.isTarget(role: "AXGroup", size: CGSize(width: 90, height: 30)))
    #expect(!StickyButtons.isTarget(role: "AXTextField", canPress: true, size: CGSize(width: 200, height: 24)))
    #expect(!StickyButtons.isTarget(role: "AXStaticText", size: CGSize(width: 50, height: 18)))
}

/// The same clicks at the same moments, whether or not the pointer is over a button the whole time.
@Test(arguments: ["click", "click2", "click3", "rightClick", "point"])
func stickyButtonsNeverChangeAClick(_ name: String) throws {
    let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Recordings/\(name).json")
    let frames = try JSONDecoder().decode(Recording.self, from: Data(contentsOf: file)).handFrames
    func events(_ onTarget: Bool) -> [String] {
        var e = PointerEngine(), s = StickyButtons(), last = 0.0, out: [String] = []
        for f in frames {
            let move = e.process(f, settings: s.adjust(PointerSettings(), onTarget: onTarget && !e.isPinching))
            if let b = e.button { out.append("\(b) \(f.time)") } else { s.moved(move, in: f.time - last) }
            last = f.time
        }
        return out
    }
    #expect(events(true) == events(false))
}
