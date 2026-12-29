import AVFoundation
import PalmwaveCore
import Vision

/// Camera in, HandFrame out. Frames are used once in memory and never saved.
final class HandTracker: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate {
    let session = AVCaptureSession()
    /// Called on the main thread.
    var onFrame: ((HandFrame) -> Void)?

    private let sessionQueue = DispatchQueue(label: "palmwave.session")
    private let frameQueue = DispatchQueue(label: "palmwave.frames")
    private let output = AVCaptureVideoDataOutput()
    private let request = VNDetectHumanHandPoseRequest()
    private var wanted = false          // sessionQueue only
    private var rate = Tuning.sleepingFPS  // sessionQueue only
    private var minInterval = 0.0       // frameQueue only
    private var lastProcessed = 0.0     // frameQueue only
    private var loggedError = false     // frameQueue only

    override init() {
        super.init()
        request.maximumHandCount = 1
        output.alwaysDiscardsLateVideoFrames = true
        output.setSampleBufferDelegate(self, queue: frameQueue)
        NotificationCenter.default.addObserver(
            self, selector: #selector(failed), name: AVCaptureSession.runtimeErrorNotification, object: session)
    }

    static func cameras() -> [AVCaptureDevice] {
        AVCaptureDevice.DiscoverySession(
            deviceTypes: [.builtInWideAngleCamera, .external, .continuityCamera],
            mediaType: .video, position: .unspecified).devices
    }

    /// The saved camera if it is connected, otherwise the built-in one.
    static func camera(id: String?) -> AVCaptureDevice? {
        let all = cameras()
        return all.first { $0.uniqueID == id } ?? all.first { $0.deviceType == .builtInWideAngleCamera } ?? all.first
    }

    func use(_ device: AVCaptureDevice) {
        sessionQueue.async { [self] in
            session.beginConfiguration()
            defer { session.commitConfiguration() }
            session.inputs.forEach(session.removeInput)
            guard let input = try? AVCaptureDeviceInput(device: device), session.canAddInput(input) else {
                Log.write("camera could not be opened: \(device.localizedName)"); return
            }
            session.addInput(input)
            if session.canSetSessionPreset(.vga640x480) { session.sessionPreset = .vga640x480 }
            if session.outputs.isEmpty, session.canAddOutput(output) { session.addOutput(output) }
            if let c = output.connection(with: .video), c.isVideoMirroringSupported {
                c.automaticallyAdjustsVideoMirroring = false
                c.isVideoMirrored = false  // Mirroring happens only in Coordinates.
            }
            Log.write("camera selected: \(device.localizedName)")
        }
    }

    /// Slows the camera itself if it can, and also skips extra frames in case it cannot.
    func setRate(_ fps: Double) {
        sessionQueue.async { self.rate = fps; self.applyRate() }
        // A little less than the full interval, so normal timing jitter does not skip an extra frame.
        frameQueue.async { self.minInterval = fps >= 30 ? 0 : 1 / fps - 0.015 }
    }

    /// Starting the camera can reset its frame rate, so this also runs after each start.
    private func applyRate() {
        guard session.isRunning, let device = (session.inputs.first as? AVCaptureDeviceInput)?.device else { return }
        let ranges = device.activeFormat.videoSupportedFrameRateRanges
        guard ranges.contains(where: { $0.minFrameRate <= rate && rate <= $0.maxFrameRate + 0.01 }) else {
            Log.write("camera cannot run at \(Int(rate)) fps, skipping frames instead"); return
        }
        do {
            try device.lockForConfiguration()
            let duration = CMTime(value: 1, timescale: CMTimeScale(rate))
            device.activeVideoMinFrameDuration = duration
            device.activeVideoMaxFrameDuration = duration
            device.unlockForConfiguration()
            Log.write("camera rate: \(Int(rate)) fps")
        } catch { Log.write("camera rate not set: \(error.localizedDescription)") }
    }

    func setRunning(_ on: Bool, wait: Bool = false) {
        let work = { [self] in
            wanted = on
            guard on != session.isRunning else { return }
            if on { session.startRunning() } else { session.stopRunning() }
            Log.write("camera session running: \(session.isRunning)")
            if on {
                applyRate()
                Log.write("Apple reaction gestures on: \(AVCaptureDevice.reactionEffectGesturesEnabled)")
            }
        }
        if wait { sessionQueue.sync(execute: work) } else { sessionQueue.async(execute: work) }
    }

    @objc private func failed(_ note: Notification) {
        Log.write("camera error: \(note.userInfo?[AVCaptureSessionErrorKey] ?? "unknown"). Trying again in 2 s.")
        sessionQueue.asyncAfter(deadline: .now() + 2) { [self] in
            if wanted && !session.isRunning { session.startRunning() }
        }
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput buffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        let now = ProcessInfo.processInfo.systemUptime
        guard now - lastProcessed >= minInterval, let image = CMSampleBufferGetImageBuffer(buffer) else { return }
        lastProcessed = now
        var joints: [PalmwaveCore.JointName: PalmwaveCore.Joint] = [:]
        do {
            try VNImageRequestHandler(cvPixelBuffer: image, orientation: .up).perform([request])
            if let points = try request.results?.first?.recognizedPoints(.all) {
                for (vision, name) in Self.names {
                    guard let p = points[vision] else { continue }
                    joints[name] = PalmwaveCore.Joint(point: Coordinates.fromVision(p.location), confidence: p.confidence)
                }
            }
        } catch {
            if !loggedError { loggedError = true; Log.write("Vision error: \(error)") }
        }
        let aspect = Double(CVPixelBufferGetWidth(image)) / Double(CVPixelBufferGetHeight(image))
        let frame = HandFrame(time: now, aspect: aspect, joints: joints)
        DispatchQueue.main.async { self.onFrame?(frame) }
    }

    private static let names: [VNHumanHandPoseObservation.JointName: PalmwaveCore.JointName] = [
        .wrist: .wrist,
        .thumbCMC: .thumbCMC, .thumbMP: .thumbMP, .thumbIP: .thumbIP, .thumbTip: .thumbTip,
        .indexMCP: .indexMCP, .indexPIP: .indexPIP, .indexDIP: .indexDIP, .indexTip: .indexTip,
        .middleMCP: .middleMCP, .middlePIP: .middlePIP, .middleDIP: .middleDIP, .middleTip: .middleTip,
        .ringMCP: .ringMCP, .ringPIP: .ringPIP, .ringDIP: .ringDIP, .ringTip: .ringTip,
        .littleMCP: .littleMCP, .littlePIP: .littlePIP, .littleDIP: .littleDIP, .littleTip: .littleTip,
    ]
}
