import CoreAudio
import Foundation

enum Microphone {
    /// Apple's own "Hey Siri" listeners are not calls.
    private static let ignored = ["com.apple.CoreSpeech", "com.apple.corespeechd"]

    private static func address(_ s: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        .init(mSelector: s, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    }

    /// The first other app that is recording sound now. Playing sound does not count.
    static func userApp() -> String? {
        guard #available(macOS 14.2, *) else { return nil }
        let system = AudioObjectID(kAudioObjectSystemObject)
        var list = address(kAudioHardwarePropertyProcessObjectList), size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &list, 0, nil, &size) == noErr, size > 0 else { return nil }
        var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &list, 0, nil, &size, &ids) == noErr else { return nil }
        for id in ids {
            var running = address(kAudioProcessPropertyIsRunningInput), on: UInt32 = 0, n = UInt32(4)
            guard AudioObjectGetPropertyData(id, &running, 0, nil, &n, &on) == noErr, on == 1 else { continue }
            var bundle = address(kAudioProcessPropertyBundleID), name: Unmanaged<CFString>?
            n = UInt32(MemoryLayout<CFString?>.size)
            AudioObjectGetPropertyData(id, &bundle, 0, nil, &n, &name)
            let app = (name?.takeRetainedValue() as String?) ?? "unknown app"
            if app != Bundle.main.bundleIdentifier, !ignored.contains(app) { return app }
        }
        return nil
    }
}
