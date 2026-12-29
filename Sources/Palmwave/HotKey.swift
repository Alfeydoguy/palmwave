import Carbon.HIToolbox

/// Control + Option + Command + a letter. Carbon hotkeys work in every app and need no permission.
final class HotKey {
    private static var nextID: UInt32 = 1
    private let id: UInt32
    private var ref: EventHotKeyRef?
    private let action: () -> Void

    init(_ name: String, key: Int, action: @escaping () -> Void) {
        self.action = action
        id = Self.nextID
        Self.nextID += 1
        var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
            // Every handler sees every hotkey, so each one must check that the press is its own.
            let me = Unmanaged<HotKey>.fromOpaque(context!).takeUnretainedValue()
            var pressed = EventHotKeyID()
            let status = GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                           nil, MemoryLayout<EventHotKeyID>.size, nil, &pressed)
            guard status == noErr, pressed.id == me.id else { return OSStatus(eventNotHandledErr) }
            me.action()
            return noErr
        }, 1, &type, Unmanaged.passUnretained(self).toOpaque(), nil)
        let status = RegisterEventHotKey(
            UInt32(key), UInt32(controlKey | optionKey | cmdKey),
            EventHotKeyID(signature: 0x504C_4D57, id: id), GetApplicationEventTarget(), 0, &ref)
        Log.write(status == noErr ? "\(name) hotkey registered" : "\(name) hotkey FAILED: \(status)")
    }
}
