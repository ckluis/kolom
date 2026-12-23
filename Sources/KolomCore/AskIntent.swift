import CoreGraphics
import Foundation

/// What a typed request ("3×2 terminals on screen 2") asks Kolom to do, once
/// the on-device model's answer has been checked. Displays are numbered from 1.
public enum AskAction: Equatable {
    case grid(columns: Int, rows: Int, display: Int)
    case desktop(display: Int)
    case column(next: Bool, display: Int)
    case focus(app: String)
    /// Open apps, or show the windows of those already open. `display` only when a screen was named.
    case open(apps: [String], display: Int?)
    case move(display: Int)
    case resize(ColumnResize)
    case theme(String)
    case undoGrid, pause, guide, performance
}

public enum AskOutcome: Equatable {
    case run(AskAction)
    case explain(String)
}

/// The actions the model may choose, in the order its instructions list them.
public let askActions = [
    "grid", "desktop", "nextColumn", "previousColumn", "openApps", "focusApp", "moveWindow", "resizeColumn", "theme", "undoGrid", "pause",
    "guide", "performance", "unknown",
]
public let askThemes = ["Light", "Dark", "Wallpaper"]
public let askSizes = ["Narrower", "Wider"] + ColumnShare.allCases.map(\.rawValue)
public let askExamples = [
    "open Safari and Notes", "3×2 terminals on screen 2", "show the desktop", "focus Safari", "make this half the screen", "move this window to screen 1",
    "undo that grid",
]

/// Check the model's structured answer. Never trust it: unknown actions, missing
/// sizes and screens that do not exist become an explanation, not a guess.
/// `text` is what the user typed; a size written in it ("4x3") wins over the model.
public func resolveAsk(_ fields: [String: Any], text: String = "", displays: Int, pointerDisplay: Int) -> AskOutcome {
    let action = fields["action"] as? String ?? "unknown"
    let named = fields["display"] as? Int ?? writtenScreen(text, displays: displays)
    if let named, !(1...max(1, displays)).contains(named) {
        return .explain("There is no screen \(named); this Mac has \(displays).")
    }
    let display = named ?? pointerDisplay
    switch action {
    case "grid":
        // A small model can reshape numbers. A written size is read from the text;
        // a bare total ("8 terminals") gets the most balanced grid of exactly that many.
        var size = writtenGridSize(text)
        if size == nil, let count = fields["count"] as? Int {
            guard count <= 60 else { return .explain("A grid can have at most 60 windows.") }
            if let columns = fields["columns"] as? Int, let rows = fields["rows"] as? Int, columns * rows == count {
                size = (columns, rows)
            } else if count > 0 {
                size = balancedGrid(count)
            }
        }
        if size == nil, let columns = fields["columns"] as? Int, let rows = fields["rows"] as? Int {
            size = (columns, rows)
        }
        guard let (columns, rows) = size else {
            return .explain("Say how many columns and rows, like “3×2 terminals”.")
        }
        guard (1...30).contains(columns), (1...30).contains(rows), columns * rows <= 60 else {
            return .explain("A grid can have at most 60 windows.")
        }
        return .run(.grid(columns: columns, rows: rows, display: display))
    case "desktop": return .run(.desktop(display: display))
    case "nextColumn", "previousColumn": return .run(.column(next: action == "nextColumn", display: display))
    case "openApps":
        let apps = namedApps(fields)
        if apps.isEmpty { return .explain("Which app should I open?") }
        guard apps.count <= 10 else { return .explain("I can open at most 10 apps at once.") }
        return .run(.open(apps: apps, display: named))
    case "focusApp":
        let app = (fields["app"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        // "Open Safari" is not only about windows that are already there.
        if text.range(of: #"\b(open|launch|start)\b"#, options: [.regularExpression, .caseInsensitive]) != nil {
            let apps = namedApps(fields)
            if !apps.isEmpty, apps.count <= 10 { return .run(.open(apps: apps, display: named)) }
        }
        return app.isEmpty ? .explain("Which app should I focus?") : .run(.focus(app: app))
    case "moveWindow":
        guard named != nil else { return .explain("Which screen should the window move to?") }
        return .run(.move(display: display))
    case "resizeColumn":
        let size = (fields["size"] as? String ?? "").lowercased()
        // As with grids, a share written in the text wins over the model's.
        if let written = writtenShare(text) { return .run(.resize(.share(written))) }
        if size == "narrower" { return .run(.resize(.narrower)) }
        if size == "wider" { return .run(.resize(.wider)) }
        guard let share = ColumnShare.allCases.first(where: { $0.rawValue.lowercased() == size }) else {
            return .explain("Say how wide: wider, narrower, a third, half, two thirds or the whole screen.")
        }
        return .run(.resize(.share(share)))
    case "theme":
        guard let theme = askThemes.first(where: { $0.lowercased() == (fields["theme"] as? String)?.lowercased() })
        else { return .explain("Kolom has Light, Dark and Wallpaper themes.") }
        return .run(.theme(theme))
    case "undoGrid": return .run(.undoGrid)
    case "pause": return .run(.pause)
    case "guide": return .run(.guide)
    case "performance": return .run(.performance)
    default:
        return .explain("I can open apps, make Terminal grids, scroll, focus apps, move and resize windows and change the theme. Try “3×2 terminals on screen 2”.")
    }
}

/// The apps in the model's answer, each once, in the order they were asked for.
func namedApps(_ fields: [String: Any]) -> [String] {
    var seen = Set<String>()
    return ((fields["apps"] as? [String] ?? []) + [fields["app"] as? String ?? ""])
        .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        .filter { !$0.isEmpty && seen.insert($0.lowercased()).inserted }
}

/// "4x3", "4 × 3" or "4 by 3" in the text: columns first, as people say grid sizes.
public func writtenGridSize(_ text: String) -> (columns: Int, rows: Int)? {
    guard
        let match = text.range(of: #"(\d+)\s*(x|×|by|\*)\s*(\d+)"#, options: [.regularExpression, .caseInsensitive])
    else { return nil }
    let numbers = text[match].split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) }
    return numbers.count == 2 ? (numbers[0], numbers[1]) : nil
}

/// "screen 2", "monitor two" or "the left display" in the text, which a small model may leave out.
public func writtenScreen(_ text: String, displays: Int) -> Int? {
    if displays > 1,
        let side = text.range(
            of: #"\b(left|right)(most)?([- ]hand)?\s+(screen|display|monitor)\b"#, options: [.regularExpression, .caseInsensitive])
    {
        return text[side].lowercased().hasPrefix("left") ? 1 : displays
    }
    let numbers = ["one", "two", "three", "four", "five", "six"]
    let pattern = #"\b(screen|display|monitor)\s+(number\s+)?(\d+|one|two|three|four|five|six)\b"#
    guard let match = text.range(of: pattern, options: [.regularExpression, .caseInsensitive]),
        let last = text[match].lowercased().split(separator: " ").last.map(String.init)
    else { return nil }
    return Int(last) ?? numbers.firstIndex(of: last).map { $0 + 1 }
}

/// "a third", "2/3" or "half" in the text.
public func writtenShare(_ text: String) -> ColumnShare? {
    let words: [(String, ColumnShare)] = [
        (#"\btwo[ -]thirds\b|\b2/3\b|⅔"#, .twoThirds), (#"\bthree[ -]quarters\b|\b3/4\b|¾"#, .threeQuarters),
        (#"\bthird\b|\b1/3\b|⅓"#, .third), (#"\bquarter\b|\b1/4\b|¼"#, .quarter), (#"\bhalf\b|\b1/2\b|½"#, .half),
    ]
    return words.first { text.range(of: $0.0, options: [.regularExpression, .caseInsensitive]) != nil }?.1
}

/// Exactly `count` cells, as square as possible, wider than tall.
public func balancedGrid(_ count: Int) -> (columns: Int, rows: Int) {
    var rows = Int(Double(count).squareRoot())
    while rows > 1, count % rows != 0 { rows -= 1 }
    return (count / max(rows, 1), max(rows, 1))
}

/// Screens are numbered left to right as they stand on the desk, then top to
/// bottom, which is how people count them.
public func askDisplayOrder(_ desk: [(id: String, frame: CGRect)]) -> [String] {
    desk.sorted { ($0.frame.minX, $0.frame.minY, $0.id) < ($1.frame.minX, $1.frame.minY, $1.id) }.map(\.id)
}
