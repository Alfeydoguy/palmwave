import AppKit
import PalmwaveCore

/// The only part of Palmwave that sends events to the Mac.
final class ActionPerformer {
    var dryRun = false

    func perform(_ action: Action) {
        guard !dryRun else { Log.write("dry run: \(action.rawValue)"); return }
        guard AXIsProcessTrusted() else { Log.write("NOT sent, Accessibility is off: \(action.rawValue)"); return }
        switch action {
        case .volumeUp: mediaKey(0)
        case .volumeDown: mediaKey(1)
        case .playPause: mediaKey(16)
        case .nextTrack: mediaKey(17)
        case .desktopLeft: key(123, [.maskControl, .maskSecondaryFn])
        case .desktopRight: key(124, [.maskControl, .maskSecondaryFn])
        }
        Log.write("sent: \(action.rawValue)")
    }

    /// Where we put the pointer lately, newest last.
    private var sent: [CGPoint] = []
    private var glide = Glide()
    private var glideTimer: Timer?

    /// Moves the pointer smoothly over about one camera frame.
    func glidePointer(_ d: CGVector, over time: TimeInterval) {
        guard d != .zero else { return }
        glide.add(d, at: ProcessInfo.processInfo.systemUptime, over: time)
        guard glideTimer == nil else { return }
        let timer = Timer(timeInterval: Tuning.glideStep, repeats: true) { [weak self] _ in
            guard let self else { return }
            self.movePointer(self.glide.step(at: ProcessInfo.processInfo.systemUptime))
            if self.glide.isDone { self.stopGlide() }
        }
        RunLoop.main.add(timer, forMode: .common)
        glideTimer = timer
    }

    /// Stops at once. Whatever is left of the movement is dropped.
    func stopGlide() {
        glideTimer?.invalidate()
        glideTimer = nil
        glide = Glide()
    }

    /// Moves the pointer by this many points. Not logged, because it happens up to 120 times per second.
    func movePointer(_ d: CGVector) {
        guard !dryRun, d != .zero, AXIsProcessTrusted(), let actual = CGEvent(source: nil)?.location else { return }
        // Continue from our own last position, unless the trackpad moved the pointer. macOS can report
        // a position that is a few steps old, so any of our recent ones counts as ours.
        let ours = isOurs(actual)
        let from = ours ? sent[sent.count - 1] : actual
        let to = Displays.clamp(CGPoint(x: from.x + d.dx, y: from.y + d.dy), to: Self.displays())
        sent = (ours ? sent.suffix(5) : [actual]) + [to]
        if let held { post(held, .drag, at: to, moved: CGVector(dx: to.x - from.x, dy: to.y - from.y)); return }
        CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: to, mouseButton: .left)?
            .post(tap: .cghidEventTap)
    }

    // MARK: Buttons

    enum Side: String { case left, right }
    private enum Step { case down, drag, up }
    /// The button that is down now. Never more than one.
    private(set) var held: Side?
    var isButtonDown: Bool { held != nil }
    private(set) var lastRelease = ""
    private var clicks = ClickCounter()
    private var clickCount = 1
    private var watchdog: Timer?
    /// Exists only while a button is down and names it, so that the next launch can release it after a crash.
    private static let flag = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/Palmwave/button-down")

    /// Finishes the current movement plus `move`, then presses the button there.
    func pressButton(_ side: Side = .left, after move: CGVector) {
        let rest = glide.finish()
        stopGlide()
        guard !isButtonDown else { return }
        guard !dryRun else { Log.write("dry run: click"); return }
        guard AXIsProcessTrusted(), let actual = CGEvent(source: nil)?.location else {
            Log.write("NOT sent, Accessibility is off: click"); return }
        let from = position(actual)
        movePointer(CGVector(dx: rest.dx + move.dx, dy: rest.dy + move.dy))
        let at = position(from)
        clickCount = side == .right ? 1 : clicks.press(at: at, time: ProcessInfo.processInfo.systemUptime, interval: NSEvent.doubleClickInterval)
        try? FileManager.default.createDirectory(at: Self.flag.deletingLastPathComponent(), withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: Self.flag.path, contents: Data(side.rawValue.utf8))
        held = side
        post(side, .down, at: at)
        keepButton()
        Log.write(side == .right ? "right button down" : "click down (\(clickCount))")
    }

    /// A quick right click: press and release together.
    func rightClick(after move: CGVector) {
        let rest = glide.finish()
        stopGlide()
        guard !isButtonDown else { return }
        guard !dryRun else { Log.write("dry run: right click"); return }
        guard AXIsProcessTrusted(), let actual = CGEvent(source: nil)?.location else {
            Log.write("NOT sent, Accessibility is off: right click"); return }
        let from = position(actual)
        movePointer(CGVector(dx: rest.dx + move.dx, dy: rest.dy + move.dy))
        let at = position(from)
        clickCount = 1
        post(.right, .down, at: at)
        post(.right, .up, at: at)
        Log.write("right click")
    }

    /// Call for every camera frame while pinched. Without frames, the button is released.
    func keepButton() {
        guard isButtonDown else { return }
        watchdog?.invalidate()
        let timer = Timer(timeInterval: Tuning.clickNoFrames, repeats: false) { [weak self] _ in self?.releaseButton("no camera frames") }
        RunLoop.main.add(timer, forMode: .common)
        watchdog = timer
    }

    /// Safe to call at any time. It always works when the button is down, even in a dry run.
    func releaseButton(_ why: String) {
        watchdog?.invalidate(); watchdog = nil
        guard let side = held else { return }
        // Finish a drag first, so that it is dropped in the right place.
        let rest = glide.finish()
        stopGlide()
        let from = position(CGEvent(source: nil)?.location ?? .zero)
        movePointer(rest)
        held = nil
        lastRelease = why
        post(side, .up, at: rest == .zero ? from : position(from))
        try? FileManager.default.removeItem(at: Self.flag)
        Log.write("\(side == .right ? "right button" : "click") up (\(why))")
    }

    /// Releases a button that a crashed or force-quit session left pressed.
    func releaseAfterCrash() {
        guard FileManager.default.fileExists(atPath: Self.flag.path), AXIsProcessTrusted() else { return }
        let name = (try? String(contentsOf: Self.flag, encoding: .utf8)) ?? ""
        post(Side(rawValue: name) ?? .left, .up, at: CGEvent(source: nil)?.location ?? .zero)
        try? FileManager.default.removeItem(at: Self.flag)
        Log.write("released a button that the last session left pressed")
    }

    private func post(_ side: Side, _ step: Step, at p: CGPoint, moved: CGVector = .zero) {
        let type: CGEventType
        switch step {
        case .down: type = side == .left ? .leftMouseDown : .rightMouseDown
        case .drag: type = side == .left ? .leftMouseDragged : .rightMouseDragged
        case .up: type = side == .left ? .leftMouseUp : .rightMouseUp
        }
        let event = CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: p, mouseButton: side == .left ? .left : .right)
        event?.setIntegerValueField(.mouseEventDeltaX, value: Int64(moved.dx.rounded()))
        event?.setIntegerValueField(.mouseEventDeltaY, value: Int64(moved.dy.rounded()))
        event?.setIntegerValueField(.mouseEventClickState, value: Int64(clickCount))
        event?.post(tap: .cghidEventTap)
    }

    /// macOS can report a position that is a few steps old. If it is one of ours, use our newest one.
    private func position(_ actual: CGPoint) -> CGPoint { isOurs(actual) ? sent[sent.count - 1] : actual }
    private func isOurs(_ p: CGPoint) -> Bool { sent.contains { abs($0.x - p.x) < 2 && abs($0.y - p.y) < 2 } }

    private static func displays() -> [CGRect] {
        var ids = [CGDirectDisplayID](repeating: 0, count: 16), n: UInt32 = 0
        guard CGGetActiveDisplayList(16, &ids, &n) == .success else { return [] }
        return ids.prefix(Int(n)).map(CGDisplayBounds)
    }

    private func mediaKey(_ code: Int) {
        for state in [0xA, 0xB] {  // Down, then up.
            NSEvent.otherEvent(
                with: .systemDefined, location: .zero, modifierFlags: .init(rawValue: UInt(state << 8)),
                timestamp: 0, windowNumber: 0, context: nil, subtype: 8,
                data1: (code << 16) | (state << 8), data2: -1)?.cgEvent?.post(tap: .cghidEventTap)
        }
    }

    /// Arrow keys need the Fn flag, or macOS ignores the desktop shortcut.
    func key(_ code: CGKeyCode, _ flags: CGEventFlags) {
        let source = CGEventSource(stateID: .hidSystemState)
        for down in [true, false] {
            let event = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: down)
            event?.flags = flags
            event?.post(tap: .cghidEventTap)
        }
    }
}
