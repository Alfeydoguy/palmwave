// Palmwave Phase 0: THROWAWAY code that proves three risks.
// (a) live hand joints, (b) media keys, (c) desktop switching.
// It does not recognize gestures. Nothing is saved except a text log of events.
import AppKit
import AVFoundation
import Vision

// MARK: - Log

enum Log {
    static let url = Bundle.main.bundleURL.deletingLastPathComponent().appendingPathComponent("phase0.log")
    private static let queue = DispatchQueue(label: "log")
    static func write(_ text: String) {
        let line = "\(ISO8601DateFormatter().string(from: Date())) \(text)\n"
        queue.async {
            if let h = try? FileHandle(forWritingTo: url) {
                h.seekToEndOfFile(); h.write(Data(line.utf8)); try? h.close()
            } else {
                try? Data(line.utf8).write(to: url)
            }
        }
    }
}

// MARK: - System events

enum MediaKey: Int { case volumeUp = 0, volumeDown = 1, playPause = 16, next = 17 }

enum Events {
    static func media(_ key: MediaKey) {
        for down in [true, false] {
            let state = down ? 0xA : 0xB
            let event = NSEvent.otherEvent(
                with: .systemDefined, location: .zero,
                modifierFlags: NSEvent.ModifierFlags(rawValue: UInt(state << 8)),
                timestamp: 0, windowNumber: 0, context: nil, subtype: 8,
                data1: (key.rawValue << 16) | (state << 8), data2: -1)
            event?.cgEvent?.post(tap: .cghidEventTap)
        }
    }

    /// Control + arrow. Real arrow keys also carry the Fn flag; without it macOS ignores the shortcut.
    static func desktop(right: Bool) {
        let source = CGEventSource(stateID: .hidSystemState)
        for down in [true, false] {
            let event = CGEvent(keyboardEventSource: source, virtualKey: right ? 124 : 123, keyDown: down)
            event?.flags = [.maskControl, .maskSecondaryFn]
            event?.post(tap: .cghidEventTap)
        }
    }
}

// MARK: - Camera and hand tracking

struct Joint { let name: VNHumanHandPoseObservation.JointName; let point: CGPoint; let confidence: Float }

final class Tracker: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate {
    let session = AVCaptureSession()
    var onFrame: (([Joint]) -> Void)?
    private let queue = DispatchQueue(label: "camera")
    private let request: VNDetectHumanHandPoseRequest = {
        let r = VNDetectHumanHandPoseRequest()
        r.maximumHandCount = 1
        return r
    }()
    private var loggedVisionError = false
    private var loggedConnection = false

    /// Returns the camera name, or nil if the camera could not be set up.
    func configure() -> String? {
        // Built-in camera on purpose: the system default could be a nearby iPhone.
        let found = AVCaptureDevice.DiscoverySession(
            deviceTypes: [.builtInWideAngleCamera], mediaType: .video, position: .unspecified)
        guard let device = found.devices.first,
              let input = try? AVCaptureDeviceInput(device: device) else { return nil }
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        if session.canSetSessionPreset(.vga640x480) { session.sessionPreset = .vga640x480 }
        let output = AVCaptureVideoDataOutput()
        output.alwaysDiscardsLateVideoFrames = true
        output.setSampleBufferDelegate(self, queue: queue)
        guard session.canAddInput(input), session.canAddOutput(output) else { return nil }
        session.addInput(input)
        session.addOutput(output)
        // Frames for Vision stay unmirrored. Only the preview is mirrored.
        if let c = output.connection(with: .video), c.isVideoMirroringSupported {
            c.automaticallyAdjustsVideoMirroring = false
            c.isVideoMirrored = false
        }
        return device.localizedName
    }

    func start() { queue.async { self.session.startRunning() } }
    func stop() { queue.sync { self.session.stopRunning() } }

    func captureOutput(_ output: AVCaptureOutput, didOutput buffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        var joints: [Joint] = []
        if !loggedConnection {
            loggedConnection = true
            Log.write("data output mirrored: \(connection.isVideoMirrored), supported: \(connection.isVideoMirroringSupported)")
        }
        do {
            try VNImageRequestHandler(cmSampleBuffer: buffer, orientation: .up).perform([request])
            if let hand = request.results?.first, let points = try? hand.recognizedPoints(.all) {
                // Vision: lower-left origin. Capture device: top-left origin.
                joints = points.map {
                    Joint(name: $0.key, point: CGPoint(x: $0.value.location.x, y: 1 - $0.value.location.y),
                          confidence: $0.value.confidence)
                }
            }
        } catch {
            if !loggedVisionError { loggedVisionError = true; Log.write("Vision error: \(error)") }
        }
        DispatchQueue.main.async { self.onFrame?(joints) }
    }
}

// MARK: - Preview with joints

final class PreviewView: NSView {
    private let preview: AVCaptureVideoPreviewLayer
    private let bones = CAShapeLayer(), good = CAShapeLayer(), weak = CAShapeLayer()
    private static let chains: [[VNHumanHandPoseObservation.JointName]] = [
        [.wrist, .thumbCMC, .thumbMP, .thumbIP, .thumbTip],
        [.wrist, .indexMCP, .indexPIP, .indexDIP, .indexTip],
        [.wrist, .middleMCP, .middlePIP, .middleDIP, .middleTip],
        [.wrist, .ringMCP, .ringPIP, .ringDIP, .ringTip],
        [.wrist, .littleMCP, .littlePIP, .littleDIP, .littleTip],
    ]

    init(session: AVCaptureSession) {
        preview = AVCaptureVideoPreviewLayer(session: session)
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.cgColor
        preview.videoGravity = .resizeAspect
        bones.strokeColor = NSColor.white.cgColor
        bones.fillColor = nil
        bones.lineWidth = 2
        good.fillColor = NSColor.systemGreen.cgColor
        weak.fillColor = NSColor.systemRed.cgColor
        for l in [preview, bones, good, weak] as [CALayer] { layer?.addSublayer(l) }
    }
    required init?(coder: NSCoder) { fatalError() }

    func mirror() {
        guard let c = preview.connection, c.isVideoMirroringSupported else { return }
        c.automaticallyAdjustsVideoMirroring = false
        c.isVideoMirrored = true
    }

    override func layout() {
        super.layout()
        for l in [preview, bones, good, weak] as [CALayer] { l.frame = bounds }
    }

    /// Applies the preview's mirroring, then flips Y: the conversion measures from the top,
    /// but this macOS layer draws from the bottom.
    private func layerPoint(_ device: CGPoint) -> CGPoint {
        let p = preview.layerPointConverted(fromCaptureDevicePoint: device)
        return CGPoint(x: p.x, y: bounds.height - p.y)
    }

    func mappingReport() -> String {
        let p = layerPoint(CGPoint(x: 0.1, y: 0.2))
        return "mapping: device(0.1,0.2) -> layer \(p) in \(preview.bounds.size), preview mirrored \(preview.connection?.isVideoMirrored ?? false), layer flipped \(preview.contentsAreFlipped()), view flipped \(isFlipped)"
    }

    func show(_ joints: [Joint]) {
        var at: [VNHumanHandPoseObservation.JointName: CGPoint] = [:]
        let goodPath = CGMutablePath(), weakPath = CGMutablePath(), bonePath = CGMutablePath()
        for j in joints where j.confidence > 0 {
            let p = layerPoint(j.point)
            let dot = CGRect(x: p.x - 5, y: p.y - 5, width: 10, height: 10)
            if j.confidence >= 0.3 { goodPath.addEllipse(in: dot); at[j.name] = p } else { weakPath.addEllipse(in: dot) }
        }
        for chain in Self.chains {
            for (a, b) in zip(chain, chain.dropFirst()) {
                if let pa = at[a], let pb = at[b] { bonePath.move(to: pa); bonePath.addLine(to: pb) }
            }
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        bones.path = bonePath; good.path = goodPath; weak.path = weakPath
        CATransaction.commit()
    }
}

// MARK: - App

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let tracker = Tracker()
    private lazy var preview = PreviewView(session: tracker.session)
    private var window: NSWindow!
    private let permissions = NSTextField(labelWithString: "")
    private let stats = NSTextField(labelWithString: "Waiting for camera…")
    private let result = NSTextField(labelWithString: "Press a button to send a command.")
    private var eventButtons: [NSButton] = []
    private var timer: Timer?

    private var cameraText = "waiting"
    private var trusted: Bool?
    private var frames = 0, framesWithHand = 0, lost = 0, totalFrames = 0
    private var handVisible = false
    private var latest: [Joint] = []
    private var lastDesktopSend: Date?

    func applicationDidFinishLaunching(_ note: Notification) {
        Log.write("launched, macOS \(ProcessInfo.processInfo.operatingSystemVersionString)")
        buildMenu()
        buildWindow()
        tracker.onFrame = { [weak self] in self?.receive($0) }
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(spaceChanged), name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.tick() }
        tick()
        AVCaptureDevice.requestAccess(for: .video) { granted in
            DispatchQueue.main.async { self.startCamera(granted) }
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ app: NSApplication) -> Bool { true }
    func applicationWillTerminate(_ note: Notification) { tracker.stop() }

    private func startCamera(_ granted: Bool) {
        guard granted else {
            cameraText = "NOT ALLOWED (System Settings > Privacy & Security > Camera)"
            Log.write("camera denied"); tick(); return
        }
        guard let name = tracker.configure() else {
            cameraText = "built-in camera not available"
            Log.write("camera setup failed"); tick(); return
        }
        preview.mirror()
        tracker.start()
        cameraText = "OK (\(name))"
        Log.write("camera started: \(name)")
        tick()
    }

    private func receive(_ joints: [Joint]) {
        if totalFrames == 0 { Log.write("first camera frame"); Log.write(preview.mappingReport()) }
        frames += 1; totalFrames += 1
        let visible = joints.contains { $0.confidence >= 0.3 }
        if visible { framesWithHand += 1 }
        if handVisible && !visible { lost += 1 }
        handVisible = visible
        latest = joints
        preview.show(joints)
    }

    private func tick() {
        let now = AXIsProcessTrusted()
        if now != trusted { trusted = now; Log.write("accessibility trusted: \(now)") }
        permissions.stringValue = "Camera: \(cameraText)     Accessibility: \(now ? "OK" : "NOT ALLOWED, so commands are off")"
        permissions.textColor = now && cameraText.hasPrefix("OK") ? .systemGreen : .systemOrange
        eventButtons.forEach { $0.isEnabled = now }
        if totalFrames > 0 {
            let ok = latest.filter { $0.confidence >= 0.3 }.count
            let mean = latest.isEmpty ? 0 : latest.map(\.confidence).reduce(0, +) / Float(latest.count)
            stats.stringValue = String(format: "%d fps    joints %d/21    confidence %.2f    hand in %d%% of frames    hand lost %d times",
                                       frames, ok, mean, frames == 0 ? 0 : framesWithHand * 100 / frames, lost)
            if totalFrames % 300 < frames { Log.write(stats.stringValue) }
        }
        frames = 0; framesWithHand = 0
    }

    @objc private func spaceChanged() {
        let ours = lastDesktopSend.map { Date().timeIntervalSince($0) < 2 } ?? false
        lastDesktopSend = nil
        report(ours ? "Desktop changed after our command. It works." : "Desktop changed (not by this app).")
    }

    private func report(_ text: String) { result.stringValue = text; Log.write(text) }

    @objc private func playPause() { Events.media(.playPause); report("Sent: play or pause") }
    @objc private func nextTrack() { Events.media(.next); report("Sent: next track") }
    @objc private func volumeDown() { Events.media(.volumeDown); report("Sent: volume down") }
    @objc private func volumeUp() { Events.media(.volumeUp); report("Sent: volume up") }
    @objc private func desktopLeft() { switchDesktop(right: false) }
    @objc private func desktopRight() { switchDesktop(right: true) }

    private func switchDesktop(right: Bool) {
        let sent = Date()
        lastDesktopSend = sent
        report("Sent: desktop \(right ? "right" : "left"). Waiting for macOS…")
        Events.desktop(right: right)
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
            guard self.lastDesktopSend == sent else { return }
            self.lastDesktopSend = nil
            self.report("Desktop did NOT change. Is there a desktop on the \(right ? "right" : "left")?")
        }
    }

    @objc private func askAccessibility() {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
    }

    private func buildMenu() {
        let main = NSMenu(), item = NSMenuItem(), menu = NSMenu()
        menu.addItem(withTitle: "Quit", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        item.submenu = menu
        main.addItem(item)
        NSApp.mainMenu = main
    }

    private func buildWindow() {
        func button(_ title: String, _ action: Selector) -> NSButton {
            let b = NSButton(title: title, target: self, action: action)
            eventButtons.append(b)
            return b
        }
        let media = NSStackView(views: [
            button("Play / Pause", #selector(playPause)), button("Next track", #selector(nextTrack)),
            button("Volume −", #selector(volumeDown)), button("Volume +", #selector(volumeUp))])
        let desktop = NSStackView(views: [
            button("← Desktop left", #selector(desktopLeft)), button("Desktop right →", #selector(desktopRight)),
            NSButton(title: "Allow Accessibility…", target: self, action: #selector(askAccessibility))])
        stats.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular)
        result.font = .boldSystemFont(ofSize: 14)

        let stack = NSStackView(views: [preview, permissions, stats, media, desktop, result])
        stack.orientation = .vertical
        stack.spacing = 10
        stack.edgeInsets = NSEdgeInsets(top: 12, left: 12, bottom: 14, right: 12)
        preview.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            preview.widthAnchor.constraint(equalToConstant: 640),
            preview.heightAnchor.constraint(equalToConstant: 480)])

        window = NSWindow(contentRect: .zero, styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: false)
        window.title = "Palmwave Phase 0 (test only)"
        window.isReleasedWhenClosed = false
        window.contentView = stack
        window.setContentSize(stack.fittingSize)
        window.collectionBehavior = [.canJoinAllSpaces]  // Stay visible when the desktop changes.
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()
