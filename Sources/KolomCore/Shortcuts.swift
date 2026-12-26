import Foundation

/// What a global shortcut can do, in the order the guide lists them.
public enum ShortcutCommand: String, CaseIterable, Codable {
    case previousColumn, nextColumn, focusWindow, desktop, ask
    case narrower, wider, carryLeft, carryRight, carryUp, carryDown, undo, arrange, commands

    public var title: String {
        switch self {
        case .previousColumn: "previous column"
        case .nextColumn: "next column"
        case .focusWindow: "focus a window by its number"
        case .desktop: "the desktop (or scroll past the end)"
        case .ask: "Ask Kolom"
        case .narrower: "narrower: sizes that fill the screen together, and the width you dragged"
        case .wider: "wider"
        case .carryLeft: "move the window left, or out of its stack"
        case .carryRight: "move the window right, or out of its stack"
        case .carryUp: "move it up its stack; on its own, on top of the column beside it"
        case .carryDown: "move it down its stack; on its own, under the column beside it"
        case .undo: "undo the last change to the layout"
        case .arrange: "move the focused window anywhere, by typing"
        case .commands: "Kolom commands"
        }
    }
    /// For a clash: "⌥D is already used for …".
    public var shortName: String {
        switch self {
        case .previousColumn: "previous column"
        case .nextColumn: "next column"
        case .focusWindow: "focusing a window by number"
        case .desktop: "the desktop"
        case .ask: "Ask Kolom"
        case .narrower: "narrower column"
        case .wider: "wider column"
        case .carryLeft: "moving a window left"
        case .carryRight: "moving a window right"
        case .carryUp: "moving a window up"
        case .carryDown: "moving a window down"
        case .undo: "undo"
        case .arrange: "arranging a window"
        case .commands: "Kolom commands"
        }
    }
    public var standard: KeyCombo {
        switch self {
        case .previousColumn: KeyCombo(123, "←", [.option])
        case .nextColumn: KeyCombo(124, "→", [.option])
        case .focusWindow: KeyCombo(18, "1", [.option])
        case .desktop: KeyCombo(2, "D", [.option])
        // Not on K: in many apps ⌘K opens a search of their own.
        case .ask: KeyCombo(49, "Space", [.control, .option])
        case .narrower: KeyCombo(123, "←", [.control, .option])
        case .wider: KeyCombo(124, "→", [.control, .option])
        case .carryLeft: KeyCombo(123, "←", [.control, .option, .shift])
        case .carryRight: KeyCombo(124, "→", [.control, .option, .shift])
        case .carryUp: KeyCombo(126, "↑", [.control, .option, .shift])
        case .carryDown: KeyCombo(125, "↓", [.control, .option, .shift])
        case .undo: KeyCombo(6, "Z", [.control, .option])
        case .arrange: KeyCombo(40, "K", [.control, .option])
        case .commands: KeyCombo(46, "M", [.option])
        }
    }
}

/// A key and its modifiers. The key is its place on the keyboard; the label is what is
/// printed there on the layout it was recorded with.
public struct KeyCombo: Codable, Equatable {
    public struct Modifiers: OptionSet, Codable, Equatable {
        public let rawValue: UInt8
        public init(rawValue: UInt8) { self.rawValue = rawValue }
        public static let control = Modifiers(rawValue: 1)
        public static let option = Modifiers(rawValue: 2)
        public static let shift = Modifiers(rawValue: 4)
        public static let command = Modifiers(rawValue: 8)
        /// In the order macOS writes them.
        public var symbols: String {
            [(Self.control, "⌃"), (.option, "⌥"), (.shift, "⇧"), (.command, "⌘")]
                .filter { contains($0.0) }.map(\.1).joined()
        }
    }
    public var key: UInt32
    public var label: String
    public var modifiers: Modifiers
    public init(_ key: UInt32, _ label: String, _ modifiers: Modifiers) {
        self.key = key
        self.label = label
        self.modifiers = modifiers
    }
    public var text: String { modifiers.symbols + label }
    /// The row of number keys, 1 to 9.
    public static let digits: [UInt32] = [18, 19, 20, 21, 23, 22, 26, 28, 25]
    public var isDigit: Bool { Self.digits.contains(key) }
    static let functionKeys: Set<UInt32> = [
        122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111, 105, 107, 113, 106, 64, 79, 80, 90,
    ]
    public var isFunctionKey: Bool { Self.functionKeys.contains(key) }
    /// Same key press; the label does not matter.
    func matches(_ other: KeyCombo) -> Bool { key == other.key && modifiers == other.modifiers }
}

/// The shortcuts in use: the standard ones, except where the user chose another or none.
public struct Shortcuts: Codable, Equatable {
    private struct Choice: Codable, Equatable { var combo: KeyCombo? }
    private var chosen: [String: Choice] = [:]
    public init() {}

    /// nil: switched off.
    public func combo(_ command: ShortcutCommand) -> KeyCombo? {
        guard let choice = chosen[command.rawValue] else { return command.standard }
        return choice.combo
    }
    public func isStandard(_ command: ShortcutCommand) -> Bool { chosen[command.rawValue] == nil }
    public var isAllStandard: Bool { chosen.isEmpty }
    /// As written in the guide and menus; "" when it is off.
    public func text(_ command: ShortcutCommand) -> String {
        guard let combo = combo(command) else { return "" }
        return command == .focusWindow ? "\(combo.modifiers.symbols)1 … 9" : combo.text
    }
    /// "⌥3" for the third window, "" past nine or when it is off.
    public func text(window number: Int) -> String {
        guard (1...9).contains(number), let combo = combo(.focusWindow) else { return "" }
        return combo.modifiers.symbols + String(number)
    }

    /// Takes the shortcut, or says why not and changes nothing.
    public mutating func set(_ command: ShortcutCommand, to combo: KeyCombo) -> String? {
        if command == .focusWindow, !combo.isDigit { return "Hold the keys you want and press a number from 1 to 9." }
        guard combo.isFunctionKey || !combo.modifiers.isDisjoint(with: [.control, .option]) else {
            return "Use ⌃ or ⌥ with the key, so that it stays free for typing and for other apps."
        }
        if let other = holder(of: combo, except: command) {
            return "\(combo.text) is already used for \(other.shortName)."
        }
        chosen[command.rawValue] = combo.matches(command.standard) ? nil : Choice(combo: combo)
        return nil
    }
    public mutating func turnOff(_ command: ShortcutCommand) { chosen[command.rawValue] = Choice(combo: nil) }
    /// Back to its standard key, or says what took that in the meantime.
    public mutating func reset(_ command: ShortcutCommand) -> String? { set(command, to: command.standard) }
    public mutating func resetAll() { chosen = [:] }

    /// The command a key press belongs to. All nine numbers belong to focusing windows.
    public func holder(of combo: KeyCombo, except command: ShortcutCommand? = nil) -> ShortcutCommand? {
        ShortcutCommand.allCases.first { other in
            guard other != command, let taken = self.combo(other) else { return false }
            if other == .focusWindow || command == .focusWindow {
                return taken.isDigit && combo.isDigit && taken.modifiers == combo.modifiers
            }
            return taken.matches(combo)
        }
    }
    /// Every key press to register, with the command it is for and, for windows, the number.
    public var bindings: [(command: ShortcutCommand, number: Int?, combo: KeyCombo)] {
        ShortcutCommand.allCases.flatMap { command -> [(ShortcutCommand, Int?, KeyCombo)] in
            guard let combo = combo(command) else { return [] }
            guard command == .focusWindow else { return [(command, nil, combo)] }
            return KeyCombo.digits.enumerated().map {
                (command, $0.offset + 1, KeyCombo($0.element, String($0.offset + 1), combo.modifiers))
            }
        }
    }
}
