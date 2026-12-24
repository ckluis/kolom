import AppKit
import Carbon
import Combine
import KolomCore

/// The user's shortcuts, and the recording of a new one in the guide.
final class ShortcutStore: ObservableObject {
    static let shared = ShortcutStore()
    private static let key = "shortcuts"
    @Published private(set) var shortcuts = Shortcuts()
    /// The command waiting for a key press. Shortcuts are off meanwhile, so that pressing
    /// one that is in use records it instead of doing it.
    @Published private(set) var recording: ShortcutCommand?
    /// Why the last press was not taken.
    @Published private(set) var problem: (command: ShortcutCommand, text: String)?
    /// Keys Kolom does not get: another app or macOS has them.
    @Published var unavailable: Set<ShortcutCommand> = []
    /// Register again, and name the new keys in the menus.
    var changed: (() -> Void)?
    private var monitor: Any?
    private var resigned: Any?

    private init() {
        // A choice that no longer reads (from a newer version) falls back to the standard keys.
        if let data = UserDefaults.standard.data(forKey: Self.key),
            let saved = try? JSONDecoder().decode(Shortcuts.self, from: data)
        {
            shortcuts = saved
        }
    }
    func text(_ command: ShortcutCommand) -> String { shortcuts.text(command) }
    /// A window's number as the rail shows it.
    func label(_ number: Int) -> String {
        let text = shortcuts.text(window: number)
        return text.isEmpty ? "\(number)" : text
    }
    /// " · ⌥D" after a menu title, or nothing when it is off.
    func suffix(_ command: ShortcutCommand) -> String {
        let text = text(command)
        return text.isEmpty ? "" : " · \(text)"
    }

    func record(_ command: ShortcutCommand, in window: NSWindow?) {
        stopRecording()
        problem = nil
        recording = command
        window?.makeKey()
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.recording != nil else { return event }
            self.pressed(event)
            return nil
        }
        resigned = NotificationCenter.default.addObserver(
            forName: NSWindow.didResignKeyNotification, object: window, queue: .main
        ) { [weak self] _ in self?.stopRecording() }
        changed?()
    }
    func stopRecording() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        if let resigned { NotificationCenter.default.removeObserver(resigned) }
        monitor = nil
        resigned = nil
        guard recording != nil else { return }
        recording = nil
        changed?()
    }
    func turnOff(_ command: ShortcutCommand) {
        problem = nil
        shortcuts.turnOff(command)
        save()
    }
    func reset(_ command: ShortcutCommand) {
        problem = shortcuts.reset(command).map { (command, $0) }
        save()
    }
    func resetAll() {
        problem = nil
        shortcuts.resetAll()
        save()
    }
    func pressed(_ event: NSEvent) {
        guard let command = recording else { return }
        let combo = KeyCombo(event)
        if combo.modifiers.isEmpty, event.keyCode == UInt16(kVK_Escape) { return stopRecording() }
        if combo.modifiers.isEmpty, event.keyCode == UInt16(kVK_Delete) {
            stopRecording()
            return turnOff(command)
        }
        let used = command == .focusWindow ? [] : Self.systemShortcuts()
        if used.contains(where: { $0.key == combo.key && $0.modifiers == combo.modifiers }) {
            problem = (command, "macOS uses \(combo.text) (System Settings → Keyboard → Keyboard Shortcuts).")
            return
        }
        if let reason = shortcuts.set(command, to: combo) {
            problem = (command, reason)
            return
        }
        problem = nil
        stopRecording()
        save()
    }
    private func save() {
        if !SmokeMode.active {
            if shortcuts.isAllStandard {
                UserDefaults.standard.removeObject(forKey: Self.key)
            } else if let data = try? JSONEncoder().encode(shortcuts) {
                UserDefaults.standard.set(data, forKey: Self.key)
            }
        }
        changed?()
    }
    /// ⌃⌥Space, Ask Kolom's standard key, also goes to the next keyboard language. macOS can
    /// list that as switched on with one language, where it does nothing.
    static func switchesLanguage(_ combo: KeyCombo) -> Bool {
        guard Int(combo.key) == kVK_Space, systemShortcuts().contains(where: { $0.key == combo.key && $0.modifiers == combo.modifiers })
        else { return false }
        let filter = [
            kTISPropertyInputSourceCategory: kTISCategoryKeyboardInputSource as Any, kTISPropertyInputSourceIsSelectCapable: true,
        ] as CFDictionary
        let sources = TISCreateInputSourceList(filter, false)?.takeRetainedValue() as? [TISInputSource]
        return (sources?.count ?? 0) > 1
    }
    /// The ones switched on in System Settings: Mission Control, Spaces, screenshots.
    private static func systemShortcuts() -> [KeyCombo] {
        var list: Unmanaged<CFArray>?
        guard CopySymbolicHotKeys(&list) == noErr, let rows = list?.takeRetainedValue() as? [[String: Any]] else {
            return []
        }
        return rows.compactMap { row in
            guard row[kHISymbolicHotKeyEnabled] as? Bool == true, let key = row[kHISymbolicHotKeyCode] as? Int,
                let flags = row[kHISymbolicHotKeyModifiers] as? Int, let code = UInt32(exactly: key)
            else { return nil }
            return KeyCombo(code, "", .init(carbon: flags))
        }
    }
}

extension KeyCombo.Modifiers {
    private static let carbon: [(KeyCombo.Modifiers, Int)] = [
        (.control, controlKey), (.option, optionKey), (.shift, shiftKey), (.command, cmdKey),
    ]
    init(carbon flags: Int) {
        self = Self.carbon.reduce(into: []) { if flags & $1.1 != 0 { $0.insert($1.0) } }
    }
    var carbonFlags: UInt32 { Self.carbon.reduce(0) { contains($1.0) ? $0 | UInt32($1.1) : $0 } }
    var eventFlags: NSEvent.ModifierFlags {
        var flags: NSEvent.ModifierFlags = []
        if contains(.control) { flags.insert(.control) }
        if contains(.option) { flags.insert(.option) }
        if contains(.shift) { flags.insert(.shift) }
        if contains(.command) { flags.insert(.command) }
        return flags
    }
}

extension KeyCombo {
    private static let names: [Int: String] = [
        kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓", kVK_Space: "Space",
        kVK_Return: "↩", kVK_ANSI_KeypadEnter: "⌤", kVK_Tab: "⇥", kVK_Delete: "⌫", kVK_ForwardDelete: "⌦",
        kVK_Escape: "⎋", kVK_Home: "↖", kVK_End: "↘", kVK_PageUp: "⇞", kVK_PageDown: "⇟",
        kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6", kVK_F7: "F7",
        kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12", kVK_F13: "F13", kVK_F14: "F14",
        kVK_F15: "F15", kVK_F16: "F16", kVK_F17: "F17", kVK_F18: "F18", kVK_F19: "F19", kVK_F20: "F20",
    ]
    init(_ event: NSEvent) {
        var modifiers: Modifiers = []
        if event.modifierFlags.contains(.control) { modifiers.insert(.control) }
        if event.modifierFlags.contains(.option) { modifiers.insert(.option) }
        if event.modifierFlags.contains(.shift) { modifiers.insert(.shift) }
        if event.modifierFlags.contains(.command) { modifiers.insert(.command) }
        // What the key types on its own on this layout, so ⌥D reads D and not ∂.
        let typed = event.characters(byApplyingModifiers: [])?.uppercased() ?? ""
        self.init(
            UInt32(event.keyCode), Self.names[Int(event.keyCode)] ?? (typed.isEmpty ? "Key \(event.keyCode)" : typed),
            modifiers)
    }
    /// For a menu item, or nil when menus cannot show the key.
    var menuKey: String? {
        let special: [Int: Int] = [
            kVK_LeftArrow: NSLeftArrowFunctionKey, kVK_RightArrow: NSRightArrowFunctionKey,
            kVK_UpArrow: NSUpArrowFunctionKey, kVK_DownArrow: NSDownArrowFunctionKey,
        ]
        if let code = special[Int(key)] { return UnicodeScalar(code).map { String(Character($0)) } }
        if Int(key) == kVK_Space { return " " }
        return label.count == 1 && Self.names[Int(key)] == nil ? label.lowercased() : nil
    }
}
