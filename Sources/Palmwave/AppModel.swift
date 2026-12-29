import AppKit
import AVFoundation
import Carbon.HIToolbox
import PalmwaveCore
import ServiceManagement
import SwiftUI

/// Numbers for the debug view. Separate from AppModel so that changing them never redraws the menu bar.
final class DebugStats: ObservableObject {
    @Published fileprivate(set) var fps = 0
    @Published fileprivate(set) var handLost = 0
    @Published fileprivate(set) var latest: HandFrame?
    @Published fileprivate(set) var secondsUntilSleep: Int?
    @Published fileprivate(set) var pose: Pose?
    @Published fileprivate(set) var pointer = PointerEngine.State.idle
    @Published fileprivate(set) var pinching = false
    @Published fileprivate(set) var sticky = false
    /// Newest first.
    @Published fileprivate(set) var fired: [HandGesture] = []
}

/// Connects the camera, the mode machine and the interface. Main thread only.
final class AppModel: ObservableObject {
    static let shared = AppModel()

    // Published only when they change, not for each camera frame.
    @Published private(set) var mode = Mode.sleeping
    @Published private(set) var reasons: Set<PauseReason> = []
    @Published private(set) var cameraAllowed = false
    @Published private(set) var cameraDenied = false
    @Published private(set) var accessibilityAllowed = false
    @Published private(set) var cameraID: String?
    @Published private(set) var cameras: [AVCaptureDevice] = []
    @Published private(set) var control = ControlMode(rawValue: UserDefaults.standard.string(forKey: "controlMode") ?? "") ?? .command
    @Published var pointerSettings = AppModel.savedPointerSettings() {
        didSet {
            UserDefaults.standard.set(pointerSettings.speed, forKey: "pointerSpeed")
            UserDefaults.standard.set(pointerSettings.smoothing, forKey: "pointerSmoothing")
            UserDefaults.standard.set(pointerSettings.acceleration, forKey: "pointerAcceleration")
            UserDefaults.standard.set(pointerSettings.sticky, forKey: "pointerSticky")
            UserDefaults.standard.set(pointerSettings.followsFinger, forKey: "pointerFollowsFinger")
        }
    }
    /// Pause while another app uses the microphone, because that usually means a call.
    @Published var pauseForCalls = UserDefaults.standard.object(forKey: "pauseForCalls") as? Bool ?? true {
        didSet { UserDefaults.standard.set(pauseForCalls, forKey: "pauseForCalls"); checkMicrophone() }
    }
    /// Not saved, so Palmwave never starts in a silent dry run.
    @Published var dryRun = false { didSet { performer.dryRun = dryRun; Log.write("dry run: \(dryRun)") } }
    @Published private(set) var opensAtLogin = SMAppService.mainApp.status == .enabled

    let stats = DebugStats()
    let performer = ActionPerformer()
    private let hud = HUD()
    let recorder = Recorder()
    let tracker = HandTracker()
    /// Joints for the debug view, at full rate.
    var onFrame: ((HandFrame?) -> Void)?

    private var machine = ModeMachine()
    private var engine = GestureEngine()
    private var pointer = PointerEngine()
    private var hotKeys: [HotKey] = []
    private var signals: [DispatchSourceSignal] = []
    private var timer: Timer?
    private var frames = 0
    private var hadHand = false
    private var lastFrame: HandFrame?
    private var lastMode: Mode?
    private var now: TimeInterval { ProcessInfo.processInfo.systemUptime }

    func launch() {
        Log.write("launched build \(Bundle.main.infoDictionary?["CFBundleVersion"] ?? "?")")
        hotKeys = [
            HotKey("pause", key: kVK_ANSI_G) { [weak self] in self?.togglePause(from: "hotkey") },
            HotKey("mode", key: kVK_ANSI_P) { [weak self] in self?.toggleControl(from: "hotkey") },
        ]
        tracker.onFrame = { [weak self] in self?.receive($0) }
        recorder.onChange = { [weak self] in self?.applyRate() }
        observeSystem()
        refreshCameras()
        machine.pause(.cameraNotAllowed)
        if CommandLine.arguments.contains("--paused") { machine.pause(.manual) }
        // The lock notification only reports changes, so check the current state once.
        if (CGSessionCopyCurrentDictionary() as? [String: Any])?["CGSSessionScreenIsLocked"] as? Bool == true {
            machine.pause(.screenLocked)
        }
        refreshPermissions()
        apply()
        if !cameraAllowed || !accessibilityAllowed { Windows.showPermissions() }
        performer.releaseAfterCrash()
        // A plain kill or a shutdown must also release the button and stop the camera.
        for number in [SIGTERM, SIGINT] {
            signal(number, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: number, queue: .main)
            source.setEventHandler { [weak self] in self?.quit(); exit(0) }
            source.resume()
            signals.append(source)
        }
        SelfCheck.runIfAsked(self)
        if CommandLine.arguments.contains("--debug-view") { Windows.showDebug() }
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.tick() }
    }

    func quit() {
        performer.stopGlide()
        performer.releaseButton("quit")
        tracker.setRunning(false, wait: true)
        Log.write("quit")
        Log.flush()
    }

    // MARK: Modes

    func togglePause(from source: String) {
        machine.toggleManualPause()
        Log.write("pause toggled by \(source)")
        apply()
    }

    /// Changes what the hand controls. It never resumes Palmwave after a pause. The gesture also wakes it; the hotkey does not.
    func toggleControl(from source: String) {
        control = control == .command ? .pointer : .command
        UserDefaults.standard.set(control.rawValue, forKey: "controlMode")
        resetEngines()
        hud.show(icon: control == .pointer ? "cursorarrow" : "hand.raised.fill")
        Log.write("control: \(control.rawValue), by \(source)")
    }

    private var lastPointerFrame: TimeInterval = 0
    private var modeSwitch = ModeSwitch()
    private var thumbsDown = ThumbsDown()
    let targets = TargetFinder()
    private var sticky = StickyButtons()
    private var lastMove = CGVector.zero
    /// For one line in the log after each use: did the pointer stick at all?
    private var movingFrames = 0, stickyFrames = 0, slowed = 0.0

    /// Fresh engines, so that nothing half-finished carries over.
    private func resetEngines() {
        performer.stopGlide()
        performer.releaseButton("mode changed")
        engine = GestureEngine()
        if movingFrames > 30 {
            Log.write("sticky buttons: over one in \(stickyFrames * 100 / movingFrames)% of \(movingFrames) frames, slowed there by \(Int(slowed / Double(max(1, stickyFrames)) * 100))%")
        }
        movingFrames = 0; stickyFrames = 0; slowed = 0
        pointer = PointerEngine()
        sticky = StickyButtons()
        targets.reset()
        lastMove = .zero
        if stats.pointer != .idle { stats.pointer = .idle }
    }

    private static func savedPointerSettings() -> PointerSettings {
        let d = UserDefaults.standard
        return PointerSettings(speed: d.object(forKey: "pointerSpeed") as? Double ?? 1,
                               smoothing: d.object(forKey: "pointerSmoothing") as? Double ?? 1,
                               acceleration: d.object(forKey: "pointerAcceleration") as? Double ?? Tuning.pointerAcceleration,
                               sticky: d.object(forKey: "pointerSticky") as? Double ?? Tuning.sticky,
                               followsFinger: d.object(forKey: "pointerFollowsFinger") as? Bool ?? true)
    }

    /// For the self-check: acts as if the camera stopped sending frames.
    var ignoresFrames = false
    func wakeForSelfCheck() { machine.wake(at: now); apply() }

    private func applyRate() {
        tracker.setRate(mode == .active || recorder.isBusy ? Tuning.activeFPS : Tuning.sleepingFPS)
    }

    /// The one place where a mode turns into camera behavior.
    private func apply(waitForCamera: Bool = false) {
        if reasons != machine.reasons { reasons = machine.reasons }
        guard machine.mode != lastMode else { return }
        mode = machine.mode
        lastMode = mode
        if control == .pointer { resetEngines() }
        let why = machine.reasons.map(\.rawValue).sorted().joined(separator: ", ")
        Log.write("mode: \(mode.rawValue)\(why.isEmpty ? "" : " (\(why))")")
        if mode == .paused { recorder.cancel() }
        applyRate()
        tracker.setRunning(mode != .paused, wait: waitForCamera)
        if mode == .paused {
            stats.latest = nil; lastFrame = nil; stats.fps = 0; frames = 0; hadHand = false; stats.pose = nil
            onFrame?(nil)
        }
    }

    private func receive(_ frame: HandFrame) {
        guard mode != .paused, !ignoresFrames else { return }  // A last frame can arrive just after a pause.
        frames += 1
        if hadHand && !frame.hasHand { stats.handLost += 1 }
        hadHand = frame.hasHand
        lastFrame = frame
        recorder.add(frame)
        // Not while the button is down, so that a drag cannot be cut off.
        if recorder.isBusy || pointer.isPinching { modeSwitch = ModeSwitch(); thumbsDown = ThumbsDown() } else {
            if thumbsDown.process(frame, sleeping: machine.mode == .sleeping) {
                thumbsDown = ThumbsDown()
                hud.show(icon: "hand.thumbsdown.fill")
                togglePause(from: "thumbs down")
                return
            }
            // It is also a fist, which must not play or pause music. The pointer ignores fists and goes on, because
            // a real click can look like a thumbs down for a few frames.
            if thumbsDown.isShowing, !(machine.mode == .active && control == .pointer) {
                engine = GestureEngine(fistWaits: true)
                machine.update(handVisible: frame.hasHand, at: now)
                apply()
                onFrame?(frame)
                return
            }
            if modeSwitch.process(frame, sleeping: machine.mode == .sleeping) {
                toggleControl(from: "gesture")
                engine = GestureEngine(fistWaits: true)
                machine.wake(at: now)
            }
            if modeSwitch.isDone {  // Until the hand lets go, it does nothing else.
                machine.update(handVisible: frame.hasHand, at: now)
                apply()
                onFrame?(frame)
                return
            }
        }
        if machine.mode == .active && control == .pointer && !recorder.isBusy {
            // Only the speed changes, so clicks work as before. Not while pinched, so a drag moves evenly.
            let wasPinching = pointer.isPinching
            let isSticky = pointerSettings.sticky > 0 && pointer.state == .moving && !wasPinching && targets.isSticky(ahead: lastMove)
            if pointer.state == .moving && !wasPinching { movingFrames += 1; if isSticky { stickyFrames += 1 } }
            if stats.sticky != isSticky { stats.sticky = isSticky }
            let settings = sticky.adjust(pointerSettings, onTarget: isSticky)
            if isSticky { slowed += 1 - settings.speed / pointerSettings.speed }
            let move = pointer.process(frame, settings: settings)
            // Going back to the target when the fingers close is not a movement of the hand.
            lastMove = pointer.button == nil ? move : .zero
            if pointer.button == nil { sticky.moved(move, in: frame.time - lastPointerFrame) }
            switch pointer.button {
            case .down: performer.pressButton(after: move)
            case .up: performer.releaseButton("fingers opened or hand lost")
            case .tap:
                performer.pressButton(after: move)
                // Long enough for apps to notice the press.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.03) { [performer] in performer.releaseButton("tap") }
            case .right: performer.rightClick(after: move)
            case .rightDown: performer.pressButton(.right, after: move)
            case nil:
                if pointer.isPinching { performer.keepButton() }
                performer.glidePointer(move, over: frame.time - lastPointerFrame)
            }
            if stats.pinching != pointer.isPinching { stats.pinching = pointer.isPinching }
            lastPointerFrame = frame.time
            if stats.pointer != pointer.state { stats.pointer = pointer.state }
            machine.update(handVisible: pointer.isUsingHand, at: now)
        } else {
            performer.releaseButton("not in use")
            machine.update(handVisible: frame.hasHand, at: now)
            for gesture in engine.process(frame, mode: machine.mode) { fire(gesture) }
            if stats.pose != engine.pose { stats.pose = engine.pose }
        }
        apply()
        onFrame?(frame)
    }

    private func fire(_ gesture: HandGesture) {
        if gesture == .wake { machine.wake(at: now) }
        stats.fired = [gesture] + stats.fired.prefix(5)
        guard !recorder.isBusy else { return }  // A recording never controls the Mac.
        hud.show(gesture)
        if let action = Action(gesture) { performer.perform(action) } else { Log.write("gesture: \(gesture.rawValue)") }
    }

    private func tick() {
        refreshPermissions()
        checkMicrophone()
        machine.update(handVisible: false, at: now)
        apply()
        stats.fps = frames; frames = 0
        stats.latest = lastFrame
        stats.secondsUntilSleep = machine.secondsUntilSleep(at: now).map { Int($0.rounded(.up)) }
    }

    // MARK: System events

    private func observeSystem() {
        let workspace = NSWorkspace.shared.notificationCenter
        workspace.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
            self?.system(.systemSleep, on: true) }
        workspace.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            self?.system(.systemSleep, on: false) }
        let distributed = DistributedNotificationCenter.default()
        distributed.addObserver(forName: .init("com.apple.screenIsLocked"), object: nil, queue: .main) { [weak self] _ in
            self?.system(.screenLocked, on: true) }
        distributed.addObserver(forName: .init("com.apple.screenIsUnlocked"), object: nil, queue: .main) { [weak self] _ in
            self?.system(.screenLocked, on: false) }
        for name in [AVCaptureDevice.wasConnectedNotification, AVCaptureDevice.wasDisconnectedNotification] {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                self?.refreshCameras() }
        }
    }

    private func system(_ reason: PauseReason, on: Bool) {
        if on { machine.pause(reason) } else { machine.clear(reason) }
        apply(waitForCamera: on)
    }

    private func checkMicrophone() {
        let app = pauseForCalls ? Microphone.userApp() : nil
        guard (app != nil) != machine.reasons.contains(.microphone) else { return }
        Log.write(app.map { "microphone in use by \($0)" } ?? "microphone free")
        system(.microphone, on: app != nil)
    }

    func toggleOpensAtLogin() {
        do {
            if opensAtLogin { try SMAppService.mainApp.unregister() } else { try SMAppService.mainApp.register() }
        } catch { Log.write("open at login not changed: \(error.localizedDescription)") }
        opensAtLogin = SMAppService.mainApp.status == .enabled
        Log.write("open at login: \(opensAtLogin)")
    }

    // MARK: Permissions

    private func refreshPermissions() {
        let status = AVCaptureDevice.authorizationStatus(for: .video)
        cameraDenied = status == .denied || status == .restricted
        if (status == .authorized) != cameraAllowed {
            cameraAllowed = status == .authorized
            Log.write("camera allowed: \(cameraAllowed)")
            if cameraAllowed { machine.clear(.cameraNotAllowed); refreshCameras() } else { machine.pause(.cameraNotAllowed) }
        }
        let trusted = AXIsProcessTrusted()
        if trusted != accessibilityAllowed {
            accessibilityAllowed = trusted
            Log.write("accessibility allowed: \(trusted)")
        }
    }

    func askCamera() {
        if cameraDenied {
            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Camera")!)
        } else {
            AVCaptureDevice.requestAccess(for: .video) { _ in
                DispatchQueue.main.async { self.refreshPermissions(); self.apply() }
            }
        }
    }

    func askAccessibility() {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
    }

    // MARK: Camera choice

    private func refreshCameras() {
        cameras = HandTracker.cameras()
        guard cameraAllowed, let device = HandTracker.camera(id: UserDefaults.standard.string(forKey: "cameraID")),
              device.uniqueID != cameraID else { return }
        cameraID = device.uniqueID
        tracker.use(device)
    }

    func choose(_ device: AVCaptureDevice) {
        UserDefaults.standard.set(device.uniqueID, forKey: "cameraID")
        refreshCameras()
    }
}
