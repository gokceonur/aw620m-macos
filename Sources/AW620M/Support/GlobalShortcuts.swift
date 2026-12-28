import AW620MKit
import Carbon.HIToolbox

/// ⌃⌥1 … ⌃⌥5 while any app is in front. The Carbon hot key API is old, but it is the only one that
/// needs no permission: the app learns about these five shortcuts and about no other key.
@MainActor
final class GlobalShortcuts {
    private var hotKeys: [EventHotKeyRef] = []
    private var taken: [Int] = []
    private var handler: EventHandlerRef?
    private let onPress: (Int) -> Void

    private static let signature: OSType = 0x4157_3632 // "AW62"
    private static let digits = [kVK_ANSI_1, kVK_ANSI_2, kVK_ANSI_3, kVK_ANSI_4, kVK_ANSI_5]

    init(onPress: @escaping (Int) -> Void) {
        self.onPress = onPress
    }

    /// Turns the shortcuts on or off. Returns the slots whose shortcut belongs to another app.
    ///
    /// The registration is exclusive: only then macOS says that another app has the shortcut, and only
    /// then no other app reacts to it too.
    func setEnabled(_ enabled: Bool) -> [Int] {
        guard enabled else {
            hotKeys.forEach { UnregisterEventHotKey($0) }
            hotKeys.removeAll()
            taken = []
            return []
        }
        guard hotKeys.isEmpty else { return taken }
        installHandler()
        taken = ProfileLibrary.slots.filter { slot in
            var hotKey: EventHotKeyRef?
            let id = EventHotKeyID(signature: Self.signature, id: UInt32(slot))
            let status = RegisterEventHotKey(
                UInt32(Self.digits[slot - 1]), UInt32(controlKey | optionKey), id, GetEventDispatcherTarget(), OptionBits(kEventHotKeyExclusive), &hotKey)
            guard status == noErr, let hotKey else { return true }
            hotKeys.append(hotKey)
            return false
        }
        return taken
    }

    private func installHandler() {
        guard handler == nil else { return }
        var pressed = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(
            GetEventDispatcherTarget(),
            { _, event, context in
                var id = EventHotKeyID()
                GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
                guard let context, id.signature == GlobalShortcuts.signature else { return OSStatus(eventNotHandledErr) }
                let slot = Int(id.id)
                // Carbon delivers hot keys on the main thread.
                MainActor.assumeIsolated { Unmanaged<GlobalShortcuts>.fromOpaque(context).takeUnretainedValue().onPress(slot) }
                return noErr
            }, 1, &pressed, Unmanaged.passUnretained(self).toOpaque(), &handler)
    }
}
