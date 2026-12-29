import AppKit
import PalmwaveCore

/// Asks macOS whether the pointer is over something small that can be clicked. Reads only the kind and size of the
/// element, never its text, and keeps nothing. Main thread only; the question itself runs in the background,
/// because a busy app can take long to answer.
final class TargetFinder {
    /// The last sticky thing that was found. Nil when the last answer was that there is none.
    private var target: CGRect?
    private(set) var lastAnswerTime = 0.0
    private var isAsking = false
    private var lastAsked = 0.0
    private let queue = DispatchQueue(label: "local.palmwave.targets", qos: .userInteractive)

    /// Call for every camera frame. True if the pointer is about to be over something sticky.
    /// `ahead` is the last movement: the pointer is still gliding there.
    func isSticky(ahead: CGVector) -> Bool {
        guard let now = CGEvent(source: nil)?.location else { return false }
        let p = CGPoint(x: now.x + ahead.dx, y: now.y + ahead.dy)
        // Never two questions at once.
        if !isAsking, ProcessInfo.processInfo.systemUptime - lastAsked >= Tuning.stickyAskEvery { ask(at: p) { _ in } }
        return target.map { $0.contains(p) || $0.contains(now) } ?? false
    }

    func ask(at p: CGPoint, then: @escaping (Bool) -> Void) {
        isAsking = true
        let start = ProcessInfo.processInfo.systemUptime
        lastAsked = start
        queue.async {
            let found = Self.find(at: p)
            DispatchQueue.main.async { [weak self] in
                self?.isAsking = false
                self?.target = found
                self?.lastAnswerTime = ProcessInfo.processInfo.systemUptime - start
                then(found != nil)
            }
        }
    }

    func reset() { target = nil }

    private static let system: AXUIElement = {
        let e = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(e, Float(Tuning.stickyPatience))
        return e
    }()

    private static func find(at p: CGPoint) -> CGRect? {
        var found: AXUIElement?
        guard AXUIElementCopyElementAtPosition(system, Float(p.x), Float(p.y), &found) == .success, var element = found else { return nil }
        // The text or picture inside a button or link is often found first, so look a few levels up.
        for _ in 0..<4 {
            AXUIElementSetMessagingTimeout(element, Float(Tuning.stickyPatience))
            guard let role = value(element, kAXRoleAttribute) as? String else { return nil }
            if let raw = value(element, kAXSizeAttribute), CFGetTypeID(raw) == AXValueGetTypeID() {
                var size = CGSize.zero
                AXValueGetValue(raw as! AXValue, .cgSize, &size)
                if StickyButtons.isTarget(role: role, canPress: canPress(element), size: size), let raw = value(element, kAXPositionAttribute),
                   CFGetTypeID(raw) == AXValueGetTypeID() {
                    var origin = CGPoint.zero
                    AXValueGetValue(raw as! AXValue, .cgPoint, &origin)
                    return CGRect(origin: origin, size: size)
                }
            }
            guard let parent = value(element, kAXParentAttribute), CFGetTypeID(parent) == AXUIElementGetTypeID() else { return nil }
            element = parent as! AXUIElement
        }
        return nil
    }

    private static func canPress(_ e: AXUIElement) -> Bool {
        var names: CFArray?
        AXUIElementCopyActionNames(e, &names)
        return (names as? [String] ?? []).contains { ["AXPress", "AXOpen", "AXPick"].contains($0) }
    }

    private static func value(_ e: AXUIElement, _ name: String) -> CFTypeRef? {
        var v: CFTypeRef?
        return AXUIElementCopyAttributeValue(e, name as CFString, &v) == .success ? v : nil
    }
}

/// `open -n build/Palmwave.app --args --check-targets` logs how many places on the screen are sticky, per app, and quits.
/// It uses no camera and reads only kinds and sizes, never text.
extension TargetFinder {
    static func checkScreen() {
        guard AXIsProcessTrusted(), let screen = NSScreen.screens.first?.frame else { Log.write("TARGETS: Accessibility is off"); return }
        var counts: [String: (all: Int, sticky: Int, kinds: [String: Int])] = [:], times: [Double] = []
        for y in stride(from: 12.0, to: screen.height, by: 30) {
            for x in stride(from: 12.0, to: screen.width, by: 40) {
                let p = CGPoint(x: x, y: y), start = ProcessInfo.processInfo.systemUptime
                let sticky = find(at: p) != nil
                times.append(ProcessInfo.processInfo.systemUptime - start)
                var e: AXUIElement?, pid: pid_t = 0
                AXUIElementCopyElementAtPosition(system, Float(p.x), Float(p.y), &e)
                if let e { AXUIElementGetPid(e, &pid) }
                let app = NSRunningApplication(processIdentifier: pid)?.localizedName ?? "nothing"
                var c = counts[app] ?? (0, 0, [:])
                c.all += 1
                if sticky { c.sticky += 1 }
                c.kinds[e.flatMap { value($0, kAXRoleAttribute) as? String } ?? "none", default: 0] += 1
                counts[app] = c
            }
        }
        checkApps()
        times.sort()
        Log.write("TARGETS: median \(Int(times[times.count / 2] * 1000)) ms, slowest 5% over \(Int(times[times.count * 95 / 100] * 1000)) ms")
        for (app, c) in counts.sorted(by: { $0.value.all > $1.value.all }) {
            Log.write("TARGETS \(app): \(c.sticky) of \(c.all) places sticky, \(c.kinds.sorted { $0.value > $1.value }.prefix(6).map { "\($0.key) \($0.value)" }.joined(separator: ", "))")
        }
    }
}

extension TargetFinder {
    /// Walks through the windows of every open app: what can be pressed, and is it sticky?
    static func checkApps() {
        for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular {
            let root = AXUIElementCreateApplication(app.processIdentifier)
            AXUIElementSetMessagingTimeout(root, 0.2)
            guard let windows = value(root, kAXWindowsAttribute) as? [AXUIElement], !windows.isEmpty else { Log.write("APP \(app.localizedName ?? "?"): no windows"); continue }
            let end = ProcessInfo.processInfo.systemUptime + 3
            var todo = windows, n = 0, press: [String: Int] = [:], missed: [String: Int] = [:], falsely: [String: Int] = [:], web = 0
            while let e = todo.popLast(), n < 6000, ProcessInfo.processInfo.systemUptime < end {
                n += 1
                AXUIElementSetMessagingTimeout(e, 0.2)
                let role = value(e, kAXRoleAttribute) as? String ?? "?", sub = value(e, kAXSubroleAttribute) as? String ?? ""
                if role == "AXWebArea" { web += 1 }
                var size = CGSize.zero
                if let raw = value(e, kAXSizeAttribute), CFGetTypeID(raw) == AXValueGetTypeID() { AXValueGetValue(raw as! AXValue, .cgSize, &size) }
                let can = canPress(e)
                let sticky = StickyButtons.isTarget(role: role, canPress: can, size: size)
                let fits = "\(Int(size.width / 100) * 100)x\(Int(size.height / 20) * 20)"
                let key = "\(role)\(sub.isEmpty ? "" : "/" + sub) \(fits)"
                if can { press[key, default: 0] += 1; if !sticky { missed[key, default: 0] += 1 } } else if sticky { falsely[key, default: 0] += 1 }
                if let c = value(e, kAXChildrenAttribute) as? [AXUIElement] { todo += c }
            }
            func text(_ d: [String: Int]) -> String { d.sorted { $0.value > $1.value }.prefix(9).map { "\($0.key) \($0.value)" }.joined(separator: ", ") }
            Log.write("APP \(app.localizedName ?? "?"): \(n) elements, \(web) web areas\(todo.isEmpty ? "" : ", not all")\n    can be pressed: \(text(press))\n    pressable but NOT sticky: \(text(missed))\n    sticky but not pressable: \(text(falsely))")
        }
    }
}
