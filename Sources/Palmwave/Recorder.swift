import AppKit
import PalmwaveCore

/// Guides Riley through one recording and saves the joint positions. Main thread only.
final class Recorder: ObservableObject {
    enum Step: Equatable { case idle, countdown(Int), act(Int), rest(Int), desk(Int) }

    @Published private(set) var step = Step.idle
    @Published private(set) var results: [Script: String] = [:]
    @Published var script = Script.thumbsDown

    static let folder = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/Palmwave/Recordings")

    private var recording: Recording?
    private var start = 0.0
    private var timer: Timer?
    private var now: TimeInterval { ProcessInfo.processInfo.systemUptime }
    var isBusy: Bool { step != .idle }
    /// Called when recording begins and ends, so the camera can run at full rate.
    var onChange: (() -> Void)?

    func begin() {
        guard !isBusy else { return }
        recording = nil
        start = now + Script.countdown
        step = .countdown(Int(Script.countdown))
        timer = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] _ in self?.update() }
        Log.write("recording started: \(script.rawValue)")
        onChange?()
    }

    func cancel() {
        guard isBusy else { return }
        finish()
        Log.write("recording cancelled: \(script.rawValue)")
    }

    func add(_ frame: HandFrame) {
        guard isBusy, frame.time >= start else { return }
        if recording == nil { recording = Recording(script: script, aspect: frame.aspect) }
        recording?.add(frame, start: start)
    }

    private func update() {
        let t = now - start
        let next: Step
        if t < 0 { next = .countdown(Int((-t).rounded(.up))) }
        else if t >= script.duration { save(); return }
        else if script == .desk { next = .desk(Int(script.duration - t)) }
        else {
            let cycle = Script.doTime + Script.restTime
            let rep = Int(t / cycle)
            next = t - Double(rep) * cycle < Script.doTime ? .act(rep + 1) : .rest(rep + 1)
        }
        guard next != step else { return }
        step = next
        if case .act = next { NSSound(named: "Glass")?.play() }
        if case .rest = next { NSSound(named: "Bottle")?.play() }
    }

    private func finish() {
        timer?.invalidate(); timer = nil
        recording = nil
        step = .idle
        onChange?()
    }

    private func save() {
        guard let r = recording else { results[script] = "No camera frames. Try again."; finish(); return }
        let url = Self.folder.appendingPathComponent("\(script.rawValue).json")
        do {
            try FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
            try JSONEncoder().encode(r).write(to: url)
            let s = r.score()
            var text = script == .desk
                ? "\(s.wrong.count) false commands, \(s.wrongWakes) false wakes"
                : "\(s.correct) of \(Script.reps) recognized"
            if script == .thumbsDown { text = "one pause in \(r.thumbsDowns().filter { $0 == 1 }.count) of \(Script.reps)" }
            if script == .rightDrag {
                let c = r.rightDrags()
                text = "one right drag in \(c.perRep.filter { $0 == 1 }.count) of \(Script.reps), other presses: \(c.other)"
            }
            if script == .switchMode {
                let c = r.switches()
                text = "one switch in \(c.perRep.filter { $0 == 1 }.count) of \(Script.reps), extra switches: \(c.extra)"
            }
            if script == .rightClick {
                let c = r.rightClicks()
                text = "right click in \(c.perRep.filter { $0 == 1 }.count) of \(Script.reps), left click in \(c.left.filter { $0 == 1 }.count) of \(Script.reps / 2), mixed up: \(c.mixedUp)"
            }
            if script == .click {
                let c = r.clicks()
                text = "one click in \(c.perRep.filter { $0 == 1 }.count) of \(Script.reps), extra clicks: \(c.extra + c.perRep.reduce(0) { $0 + max(0, $1 - 1) })"
            }
            if script == .point {
                let p = r.pointing()
                text = "pointing seen \(Int(p.share * 100))% of the time, lost \(p.losses) times"
            }
            if s.doubled > 0 { text += ", \(s.doubled) fired twice" }
            if script.expected != nil && !s.wrong.isEmpty { text += ", \(s.wrong.count) wrong" }
            results[script] = text
            Log.write("recording saved: \(script.rawValue), \(r.frames.count) frames, \(text)")
        } catch {
            results[script] = "Not saved: \(error.localizedDescription)"
            Log.write("recording NOT saved: \(error)")
        }
        finish()
        NSSound(named: "Hero")?.play()
        // Move on to the next one, so Riley only has to press Record.
        if let i = Script.allCases.firstIndex(of: script), i + 1 < Script.allCases.count { script = Script.allCases[i + 1] }
    }
}
