import AppKit
import Carbon
import KolomCore
final class Hotkeys {
    var refs: [EventHotKeyRef] = []
    var handler: EventHandlerRef?
    /// The command, and the number for focusing a window.
    var action: ((ShortcutCommand, Int?) -> Void)?
    private(set) var failures: Set<ShortcutCommand> = []
    private var registered: [(command: ShortcutCommand, number: Int?, combo: KeyCombo)] = []
    init() {
        var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(
            GetApplicationEventTarget(),
            { _, event, context in
                guard let event, let context else { return OSStatus(eventNotHandledErr) }
                var key = EventHotKeyID()
                let status = GetEventParameter(
                    event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                    MemoryLayout<EventHotKeyID>.size, nil, &key)
                guard status == noErr else { return status }
                let keys = Unmanaged<Hotkeys>.fromOpaque(context).takeUnretainedValue()
                if keys.registered.indices.contains(Int(key.id)) {
                    let binding = keys.registered[Int(key.id)]
                    keys.action?(binding.command, binding.number)
                }
                return noErr
            }, 1, &type, Unmanaged.passUnretained(self).toOpaque(), &handler)
    }
    func register(_ shortcuts: Shortcuts) {
        unregister()
        failures = []
        registered = shortcuts.bindings
        for (index, binding) in registered.enumerated() {
            var ref: EventHotKeyRef?
            let result = RegisterEventHotKey(
                binding.combo.key, binding.combo.modifiers.carbonFlags,
                EventHotKeyID(signature: 0x4B4F4C4D, id: UInt32(index)), GetApplicationEventTarget(), 0, &ref)
            if result == noErr, let ref { refs.append(ref) } else { failures.insert(binding.command) }
        }
    }
    func unregister() {
        refs.forEach { UnregisterEventHotKey($0) }
        refs = []
    }
    deinit {
        unregister()
        if let handler { RemoveEventHandler(handler) }
    }
}
