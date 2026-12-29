import PalmwaveCore
import SwiftUI

struct MenuContent: View {
    @ObservedObject var model: AppModel

    var body: some View {
        Text(status)
        Divider()
        Button((model.reasons.contains(.manual) ? "Resume" : "Pause") + "   ⌃⌥⌘G") { model.togglePause(from: "menu") }
        Button((model.control == .pointer ? "Switch to Commands" : "Switch to Pointer") + "   ⌃⌥⌘P") { model.toggleControl(from: "menu") }
        Divider()
        Menu("Camera") {
            ForEach(model.cameras, id: \.uniqueID) { camera in
                Button((camera.uniqueID == model.cameraID ? "✓ " : "    ") + camera.localizedName) { model.choose(camera) }
            }
        }
        Toggle("Pause During Calls", isOn: $model.pauseForCalls)
        Toggle("Open at Login", isOn: Binding(get: { model.opensAtLogin }, set: { _ in model.toggleOpensAtLogin() }))
        Divider()
        Button("Pointer Settings…") { Windows.showPointerSettings() }
        Button("Debug View…") { Windows.showDebug() }
        Button(model.cameraAllowed && model.accessibilityAllowed ? "Permissions…" : "⚠️ Permissions needed…") {
            Windows.showPermissions()
        }
        Divider()
        Button("Quit Palmwave") { NSApp.terminate(nil) }
    }

    private var status: String {
        let r = model.reasons
        switch model.mode {
        case .active: return (model.control == .pointer ? "Pointer" : "Commands") + (model.dryRun ? " (dry run)" : "")
        case .sleeping: return "Sleeping (\(model.control == .pointer ? "pointer" : "commands"))"
        case .paused:
            if r.contains(.cameraNotAllowed) { return "Paused: camera not allowed" }
            if r.contains(.manual) { return "Paused: camera off" }
            if r.contains(.microphone) { return "Paused: microphone in use" }
            return "Paused: Mac locked or asleep"
        }
    }
}

extension Mode {
    var icon: String {
        switch self {
        case .paused: return "hand.raised.slash"
        case .sleeping: return "moon.zzz"
        case .active: return "hand.raised.fill"
        }
    }
}

struct PointerSettingsView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("Steer with").frame(width: 90, alignment: .leading)
                Picker("", selection: $model.pointerSettings.followsFinger) {
                    Text("Fingertip").tag(true)
                    Text("Whole hand").tag(false)
                }.pickerStyle(.segmented).labelsHidden()
            }
            row("Speed", $model.pointerSettings.speed, 0.4...2.5, "Slow", "Fast")
            row("Acceleration", $model.pointerSettings.acceleration, 0...1, "Off", "Strong")
            row("Sticky buttons", $model.pointerSettings.sticky, 0...0.8, "Off", "Strong")
            row("Smoothing", $model.pointerSettings.smoothing, 0.4...2.5, "Quick", "Steady")
            HStack {
                Text("Changes work right away.").foregroundStyle(.secondary)
                Spacer()
                Button("Reset") { model.pointerSettings = PointerSettings() }
            }
        }
        .padding(20).frame(width: 420)
    }

    private func row(_ title: String, _ value: Binding<Double>, _ range: ClosedRange<Double>, _ low: String, _ high: String) -> some View {
        HStack {
            Text(title).frame(width: 95, alignment: .leading)
            Slider(value: value, in: range) { EmptyView() } minimumValueLabel: { Text(low) } maximumValueLabel: { Text(high) }
        }
    }
}

struct PermissionsView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Palmwave needs two permissions").font(.title2.bold())
            row("Camera", "Finds your hand. Pictures stay on this Mac and are never saved.",
                ok: model.cameraAllowed, button: model.cameraDenied ? "Open Settings" : "Allow", action: model.askCamera)
            row("Accessibility", "Lets gestures press keys for you. Without it, gestures do nothing.",
                ok: model.accessibilityAllowed, button: "Allow", action: model.askAccessibility)
            Text(model.cameraAllowed && model.accessibilityAllowed
                 ? "All set. Look for the Palmwave icon in the menu bar."
                 : "This window updates by itself.")
                .foregroundStyle(.secondary)
        }
        .padding(24)
        .frame(width: 460)
    }

    private func row(_ title: String, _ text: String, ok: Bool, button: String, action: @escaping () -> Void) -> some View {
        HStack(spacing: 12) {
            Image(systemName: ok ? "checkmark.circle.fill" : "exclamationmark.circle")
                .font(.title2).foregroundStyle(ok ? .green : .orange)
            VStack(alignment: .leading) {
                Text(title).bold()
                Text(text).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            if !ok { Button(button, action: action) }
        }
    }
}

extension HandGesture {
    var title: String {
        switch self {
        case .wake: return "Wake"
        case .fist: return "Fist (play or pause)"
        case .threeFingers: return "Three fingers (next track)"
        case .volumeUp: return "Volume up"
        case .volumeDown: return "Volume down"
        case .swipeLeft: return "Swipe left"
        case .swipeRight: return "Swipe right"
        }
    }
}

extension Script {
    var title: String { expected?.title ?? (self == .point ? "Pointing (40 s)" : self == .click ? "Pinch clicks (40 s)" : self == .rightClick ? "Right clicks (40 s)" : self == .switchMode ? "Mode switch (40 s)" : self == .rightDrag ? "Right drags (40 s)" : self == .thumbsDown ? "Thumbs down (40 s)" : "Normal desk movement (5 min)") }
    var instruction: String {
        switch self {
        case .wake: return "Open palm, hold still"
        case .fist: return "Make a fist"
        case .threeFingers: return "Index, middle and ring fingers up"
        case .volumeUp: return "Pinch thumb and index, move UP"
        case .volumeDown: return "Pinch thumb and index, move DOWN"
        case .swipeLeft: return "Open palm, quick swipe LEFT"
        case .swipeRight: return "Open palm, quick swipe RIGHT"
        case .point: return "Point with your index finger"
        case .click: return "Point, then pinch ONCE"
        case .rightClick: return "TWO fingers: point, pinch ONCE"
        case .switchMode: return "Thumb, index and middle OUT, hold still"
        case .thumbsDown: return "THUMBS DOWN and hold"
        case .rightDrag: return "TWO fingers: pinch, HOLD and move"
        case .desk: return "Work normally: type, drink, scratch your face"
        }
    }
}

struct DebugView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var stats: DebugStats
    @ObservedObject var recorder: Recorder

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            PreviewView(model: model).frame(width: 640, height: 480).overlay(alignment: .top) { prompt }
            HStack {
                Label(state, systemImage: model.mode.icon).font(.headline)
                Spacer()
                Button(model.reasons.contains(.manual) ? "Resume" : "Pause") { model.togglePause(from: "debug view") }
            }
            Text(numbers).font(.body.monospacedDigit())
            Text(model.control == .pointer ? "Pointer: \(pointerState)" : "Hand shape: \(shape)")
            Text("Recognized: " + (stats.fired.isEmpty ? "nothing yet" : stats.fired.map(\.title).joined(separator: "  ←  ")))
                .lineLimit(1).bold()
            Toggle("Dry run: name gestures, but send nothing to the Mac", isOn: $model.dryRun)
            Divider()
            HStack {
                Picker("Record", selection: $recorder.script) {
                    ForEach(Script.allCases, id: \.self) { s in
                        Text(s.title + (recorder.results[s] == nil ? "" : "  ✓")).tag(s)
                    }
                }
                .disabled(recorder.isBusy).frame(width: 330)
                Button(recorder.isBusy ? "Cancel" : "Record") { recorder.isBusy ? recorder.cancel() : recorder.begin() }
                    .disabled(model.mode == .paused)
            }
            ForEach(Script.allCases.filter { recorder.results[$0] != nil }, id: \.self) { s in
                Text("\(s.title): \(recorder.results[s] ?? "")").font(.callout)
            }
        }
        .padding(14)
        .frame(width: 668)
    }

    @ViewBuilder private var prompt: some View {
        switch recorder.step {
        case .idle: EmptyView()
        case .countdown(let n): banner("\(recorder.script.instruction). Starts in \(n)", .blue)
        case .act(let n): banner("\(n) of \(Script.reps):  \(recorder.script == .point ? (n % 2 == 1 ? "Point and hold STILL" : "Point and MOVE around") : recorder.script.instruction)", .green)
        case .rest(let n): banner("\(n) of \(Script.reps):  \(recorder.script == .point ? "Make a fist" : recorder.script == .click ? (n % 2 == 1 ? "Keep pointing" : "Make a fist") : recorder.script == .rightClick ? (n % 2 == 1 ? "ONE finger: pinch ONCE" : "Make a fist") : recorder.script == .switchMode ? (n % 2 == 1 ? "TWO fingers, thumb IN: move around" : "Make a fist") : recorder.script == .thumbsDown ? (n % 2 == 1 ? "Relax" : "Make a normal fist") : recorder.script == .rightDrag ? (n % 2 == 1 ? "Open, point with TWO fingers" : "Make a fist and move it") : "Relax")", .gray)
        case .desk(let s): banner("\(recorder.script.instruction).  \(s / 60):\(String(format: "%02d", s % 60))", .green)
        }
    }

    private func banner(_ text: String, _ color: Color) -> some View {
        Text(text).font(.title2.bold()).foregroundStyle(.white)
            .padding(10).frame(maxWidth: .infinity).background(color.opacity(0.85))
    }

    private var pointerState: String {
        switch stats.pointer {
        case .idle: return "waiting for a pointing finger"
        case .moving: return stats.pinching ? "CLICK (pinched)" : stats.sticky ? "moving, over a button (slower)" : "moving"
        case .hold: return "held (not pointing)"
        }
    }

    private var shape: String {
        switch stats.pose {
        case .openPalm: return "open palm"
        case .fist: return "fist"
        case .threeFingers: return "three fingers"
        case .pinch: return "pinch"
        case nil: return "none"
        }
    }

    private var state: String {
        model.mode.rawValue.capitalized + (stats.secondsUntilSleep.map { "   sleeps in \($0) s without a hand" } ?? "")
    }

    private var numbers: String {
        let joints = stats.latest?.joints.values.map(\.confidence) ?? []
        let mean = joints.isEmpty ? 0 : joints.reduce(0, +) / Float(joints.count)
        return String(format: "%d fps    joints %d/21    confidence %.2f    hand lost %d times",
                      stats.fps, stats.latest?.reliableCount ?? 0, mean, stats.handLost)
    }
}

/// Plain AppKit windows, because a menu bar app has no main window to open them from.
enum Windows {
    private static var open: [String: NSWindow] = [:]

    static func showPermissions() { show("Palmwave Permissions", PermissionsView(model: .shared)) }
    static func showPointerSettings() { show("Pointer Settings", PointerSettingsView(model: .shared)) }
    static func showDebug() { show("Palmwave Debug View", DebugView(model: .shared, stats: AppModel.shared.stats, recorder: AppModel.shared.recorder)) }

    private static func show(_ title: String, _ view: some View) {
        if open[title] == nil {
            let w = NSWindow(contentViewController: NSHostingController(rootView: view))
            w.title = title
            w.styleMask = [.titled, .closable, .miniaturizable]
            w.isReleasedWhenClosed = false
            w.center()
            open[title] = w
            // Drop the window on close, or the camera preview would keep drawing.
            NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: w, queue: .main) { [weak w] _ in
                if title.contains("Debug") { AppModel.shared.onFrame = nil }
                w?.contentViewController = nil
                open[title] = nil
            }
        }
        NSApp.activate(ignoringOtherApps: true)
        open[title]?.makeKeyAndOrderFront(nil)
    }
}
