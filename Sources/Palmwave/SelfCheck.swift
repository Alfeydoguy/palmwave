import AppKit
import PalmwaveCore

/// `open build/Palmwave.app --args --self-check` presses the real hotkeys and volume keys and moves the pointer,
/// so that the safety stop can be tested without a person. Results go to the log.
enum SelfCheck {
    static func runIfAsked(_ model: AppModel) {
        guard CommandLine.arguments.contains("--self-check") else { return }
        Log.write("SELF-CHECK waiting until the Mac is unlocked and the camera runs")
        Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { timer in
            guard model.mode == .sleeping, model.tracker.session.isRunning else { return }
            timer.invalidate()
            run(model)
        }
    }

    private static func run(_ model: AppModel) {
        let original = model.control
        let other: ControlMode = original == .command ? .pointer : .command
        func press(_ key: CGKeyCode) { model.performer.key(key, [.maskControl, .maskAlternate, .maskCommand]) }
        func check(_ what: String, _ ok: Bool) { Log.write("SELF-CHECK \(ok ? "PASS" : "FAIL"): \(what)") }
        let g: CGKeyCode = 5, p: CGKeyCode = 35
        let target = ClickTarget()
        var back = CGPoint.zero
        model.ignoresFrames = true  // A hand in view must not disturb the checks.
        let steps: [(Double, () -> Void)] = [
            (1, { press(p) }),
            (1, { check("P changes the mode and nothing else", model.control == other && model.mode == .sleeping); press(g) }),
            (2, { check("G pauses and keeps the mode", model.reasons == [.manual] && model.control == other)
                  check("camera stopped", !model.tracker.session.isRunning); press(p) }),
            (1, { check("P while paused does not resume", model.reasons == [.manual] && model.control == original); press(g) }),
            (3, { check("G resumes", model.mode == .sleeping && model.tracker.session.isRunning)
                  model.wakeForSelfCheck(); check("active", model.mode == .active); press(g) }),
            (1, { check("G pauses from Active", model.reasons == [.manual]); press(g) }),
            (2, {
                let from = CGEvent(source: nil)?.location ?? .zero
                let step = from.x > 200 ? -60.0 : 60.0
                // Six movements, 40 ms apart, like camera frames.
                for i in 0..<6 {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.04 * Double(i)) {
                        model.performer.glidePointer(CGVector(dx: step / 6, dy: 0), over: 0.04)
                    }
                }
                var seen = Set<Int>()
                let watch = Timer.scheduledTimer(withTimeInterval: 0.004, repeats: true) { _ in
                    seen.insert(Int((CGEvent(source: nil)?.location ?? .zero).x * 10))
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                    watch.invalidate()
                    check("pointer glided through \(seen.count) positions, not 7", seen.count > 14)
                    let to = CGEvent(source: nil)?.location ?? .zero
                    check("pointer moved \(Int(to.x - from.x)) of \(Int(step)) points", abs(to.x - from.x - step) < 2)
                    model.performer.movePointer(CGVector(dx: from.x - to.x, dy: from.y - to.y))
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                        let start = CGEvent(source: nil)?.location ?? .zero
                        model.performer.glidePointer(CGVector(dx: step, dy: 0), over: 0.05)
                        model.performer.stopGlide()
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                            check("stopping ends a glide at once", CGEvent(source: nil)?.location == start)
                        }
                    }
                } }),
            (1, { target.show() }),
            (1, { // Click, then double click, then a press that nobody releases.
                let b = model.performer
                back = CGEvent(source: nil)?.location ?? .zero
                b.movePointer(CGVector(dx: target.center.x - back.x, dy: target.center.y - back.y))
                func at(_ t: Double, _ work: @escaping () -> Void) { DispatchQueue.main.asyncAfter(deadline: .now() + t, execute: work) }
                at(0.2) { target.press(b) }
                at(0.3) { b.releaseButton("self-check") }
                at(1.2) { target.press(b) }; at(1.28) { b.releaseButton("self-check") }
                at(1.4) { target.press(b) }; at(1.48) { b.releaseButton("self-check") }
                at(2.3) { target.press(b) }
            }),
            (3.2, {
                check("click, double click and lost camera give \(target.view.log)",
                      target.view.log == ["down1", "up1", "down1", "up1", "down2", "up2", "down1", "up1"])
                check("no camera frames released the button", model.performer.lastRelease == "no camera frames")
                target.view.log = []
                target.press(model.performer)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { press(p) }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                    check("changing the mode releases the button", model.performer.lastRelease == "mode changed" && !model.performer.isButtonDown && target.view.log.count == 2)
                    press(p)
                } }),
            (1, { target.view.log = []
                let b = model.performer
                target.press(b)
                for i in 1...5 { DispatchQueue.main.asyncAfter(deadline: .now() + 0.04 * Double(i)) {
                    guard target.isUnderPointer else { b.releaseButton("disturbed"); return }
                    b.keepButton(); b.glidePointer(CGVector(dx: 10, dy: 0), over: 0.04) } }
                // Released while still gliding: the rest must arrive before the drop.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.215) { b.releaseButton("self-check") }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                    check("drag gives \(target.view.log), moved \(Int(target.view.dragged.dx.rounded())) of 50 points",
                          target.view.log == ["down1", "drag", "up1"] && abs(target.view.dragged.dx - 50) < 2)
                    b.movePointer(CGVector(dx: -50, dy: 0))
                    target.view.log = []
                    if target.isUnderPointer { b.rightClick(after: .zero) }
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.75) {
                    check("right click gives \(target.view.log)", target.view.log == ["right down", "right up"])
                } }),
            (0.5, { model.targets.ask(at: target.buttonCenter) { onButton in
                let ms = Int(model.targets.lastAnswerTime * 1000)
                model.targets.ask(at: target.center) { beside in
                    check("a button is found in \(ms) ms, and the empty area is not one", onButton && !beside)
                    model.targets.reset()
                } } }),
            (1, { target.view.log = []  // Right drag. Nobody releases it at the end.
                let b = model.performer
                target.press(b, .right)
                for i in 1...5 { DispatchQueue.main.asyncAfter(deadline: .now() + 0.04 * Double(i)) {
                    guard target.isUnderPointer else { b.releaseButton("disturbed"); return }
                    b.keepButton(); b.glidePointer(CGVector(dx: 10, dy: 0), over: 0.04) } }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                    check("right drag and lost camera give \(target.view.log), moved \(Int(target.view.dragged.dx.rounded())) of 50 points",
                          target.view.log == ["right down", "right drag", "right up"] && abs(target.view.dragged.dx - 50) < 2
                          && b.lastRelease == "no camera frames" && !b.isButtonDown)
                    b.movePointer(CGVector(dx: -50, dy: 0))
                } }),
            (1.2, { target.view.log = []
                if model.control != .pointer { press(p) }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { target.press(model.performer) }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { press(g) }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.55) {
                    check("pausing releases the button", model.performer.lastRelease == "mode changed" && !model.performer.isButtonDown && target.view.log.count == 2 && model.reasons == [.manual])
                    press(g)
                    if model.control != original { press(p) }
                    target.window.close()
                    let to = CGEvent(source: nil)?.location ?? .zero
                    model.performer.movePointer(CGVector(dx: back.x - to.x, dy: back.y - to.y))
                } }),
            (2, { model.performer.perform(.volumeUp) }),
            (2, { model.performer.perform(.volumeDown); check("mode is as before", model.control == original)
                  model.ignoresFrames = false
                  Log.write("SELF-CHECK done") }),
        ]
        var at = 0.0
        for (wait, work) in steps {
            at += wait
            DispatchQueue.main.asyncAfter(deadline: .now() + at, execute: work)
        }
    }
}

/// A small window that the self-check clicks, so that it never clicks anything else.
private final class ClickTarget {
    final class View: NSView {
        var log: [String] = []
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func mouseDown(with e: NSEvent) { start = e.locationInWindow; log.append("down\(e.clickCount)") }
        var dragged = CGVector.zero, start = CGPoint.zero
        override func mouseDragged(with e: NSEvent) {
            if log.last != "drag" { log.append("drag") }
            dragged = CGVector(dx: e.locationInWindow.x - start.x, dy: e.locationInWindow.y - start.y)
        }
        override func rightMouseDown(with e: NSEvent) { start = e.locationInWindow; log.append("right down") }
        override func rightMouseDragged(with e: NSEvent) {
            if log.last != "right drag" { log.append("right drag") }
            dragged = CGVector(dx: e.locationInWindow.x - start.x, dy: e.locationInWindow.y - start.y)
        }
        override func rightMouseUp(with e: NSEvent) { log.append("right up") }
        override func mouseUp(with e: NSEvent) { log.append("up\(e.clickCount)") }
        override func draw(_ r: NSRect) {
            NSColor.systemGreen.setFill(); bounds.fill()
            "Palmwave click test".draw(at: NSPoint(x: 20, y: 60), withAttributes: [.font: NSFont.boldSystemFont(ofSize: 16)])
        }
    }
    let view = View(frame: NSRect(x: 0, y: 0, width: 220, height: 140))
    lazy var window: NSPanel = {
        let w = NSPanel(contentRect: view.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        w.isReleasedWhenClosed = false
        w.level = .screenSaver
        w.contentView = view
        w.center()
        return w
    }()
    /// Top-left origin, as mouse events use.
    var center: CGPoint { CGPoint(x: window.frame.midX, y: NSScreen.screens[0].frame.maxY - window.frame.midY) }
    func show() {
        button.frame = NSRect(x: 10, y: 108, width: 70, height: 24)
        view.addSubview(button)
        window.orderFrontRegardless()
    }
    /// Only to be found, never clicked.
    let button = NSButton(title: "Button", target: nil, action: nil)
    /// Top-left origin.
    var buttonCenter: CGPoint {
        CGPoint(x: window.frame.minX + button.frame.midX, y: NSScreen.screens[0].frame.maxY - window.frame.minY - button.frame.midY)
    }
    /// False once someone moves the mouse away during the check. Then nothing may be clicked.
    private var disturbed = false
    var isUnderPointer: Bool {
        let inside = window.isVisible && window.frame.insetBy(dx: 5, dy: 5).contains(NSEvent.mouseLocation)
            && NSWindow.windowNumber(at: NSEvent.mouseLocation, belowWindowWithWindowNumber: 0) == window.windowNumber
        if !inside && !disturbed { disturbed = true; Log.write("SELF-CHECK FAIL: DISTURBED, the pointer left the test window, no more clicks") }
        return !disturbed
    }
    func press(_ performer: ActionPerformer, _ side: ActionPerformer.Side = .left) { if isUnderPointer { performer.pressButton(side, after: .zero) } }
}
