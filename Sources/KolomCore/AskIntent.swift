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
    /// `app` nil means the window in use, here and below.
    case move(app: String? = nil, display: Int)
    case resize(ColumnResize, app: String? = nil)
    case reorder(app: String? = nil, AskPlace)
    /// These apps first in their strip, in this order.
    case order(apps: [String])
    case closeWindow(app: String? = nil)
    case quit(apps: [String])
    case hide(apps: [String])
    case theme(String)
    case undoGrid, pause, guide, performance
    /// The last change to the layout, back and forth.
    case undo, redo
    /// `replacing`: a setup with that name exists.
    case save(name: String, replacing: Bool = false)
    case setUp(name: String)
    case setups
    case forget(name: String)
    /// A window found by its title, which only the check before running can name.
    case closeTitled(id: String, title: String)
    case check(MacQuestion)
    // Of windows the model picked from those that are open, by their ids.
    /// Next to each other, sharing the screen, or in one column.
    case gather([String], stacked: Bool)
    /// Every app's windows together, at sizes that fit.
    case tidy(display: Int?)
    case show(String)
    case place([String], first: Bool)
    case put([String], beside: String, after: Bool)
    case trade(String, String)
    case sizes([String], ColumnResize)
    case send([String], display: Int)
    case closeWindows([String])
    case answer(String)
    /// `beside`: the window it opens from.
    case new(NewPiece, app: String, beside: String, count: Int = 1, display: Int? = nil)
    /// Web pages, each in a tab of its own. `app` nil: the browser macOS uses.
    case sites([AskSite], NewPiece, app: String?, beside: String?)
}

/// Where "put Slack left of Safari" or "move this to the front" wants a window.
public enum AskPlace: Equatable {
    case step(CarryDirection)
    case first, last
    case beside(app: String, Placement)
    case swap(app: String)
}

public enum AskOutcome: Equatable {
    case run(AskAction)
    case explain(String)
}

/// The actions the model may choose, in the order its instructions list them.
public let askActions = [
    "grid", "desktop", "nextColumn", "previousColumn", "openApps", "focusApp", "moveWindow", "reorder", "resizeColumn",
    "closeWindow", "quitApps", "hideApps", "theme", "undo", "undoGrid", "pause",
    "guide", "performance", "checkMac", "unknown",
]
public let askThemes = ["Light", "Dark", "Wallpaper"]
public let askSizes = ["Narrower", "Wider"] + ColumnShare.allCases.map(\.rawValue)
public let askExamples = [
    "clean this up", "put all my browser windows side by side", "what do I have open?", "open Notes, then put it first", "3×2 terminals on screen 2",
    "save this as Writing", "which app uses the most memory?",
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
    // The app the request is about, when it really names one: "this window" has none.
    let subject = namedApps(["app": fields["app"] ?? ""]).first { mentions(text, app: $0) }
    // Closing takes only apps that were said, never one the model thought of.
    func said() -> [String]? {
        let apps = namedApps(fields)
        return apps.allSatisfy { mentions(text, app: $0) } ? apps : nil
    }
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
        return app.isEmpty || !mentions(text, app: app) ? .explain("Which app should I focus?") : .run(.focus(app: app))
    case "moveWindow":
        guard named != nil else { return .explain("Which screen should the window move to?") }
        return .run(.move(app: subject, display: display))
    case "reorder":
        // The model only recognises these; where the window goes is read from the words.
        return .explain("Where should it go? Try “put Slack before Safari”, “move this left” or “move Notes to the front”.")
    case "closeWindow":
        // An app that was named but got lost must not close the window in use instead.
        if subject == nil, !text.isEmpty,
            text.range(of: #"\b(this|the|current|focused|my)\s+(window|one)\b|\bclose\s+(this|it|that)\b|^\W*close\W*$"#,
                options: [.regularExpression, .caseInsensitive]) == nil
        { return .explain("Which window should I close? Say “close this window”, or name an app to quit it.") }
        return .run(.closeWindow(app: subject))
    case "quitApps", "hideApps":
        guard let apps = said(), !apps.isEmpty else {
            return .explain("Name the apps to \(action == "quitApps" ? "quit" : "hide"), like “\(action == "quitApps" ? "quit" : "hide") Safari and Notes”.")
        }
        return .run(action == "quitApps" ? .quit(apps: apps) : .hide(apps: apps))
    case "resizeColumn":
        let size = (fields["size"] as? String ?? "").lowercased()
        // "Make the Notes window narrower" must not change the window in use.
        let subject = subject ?? writtenResizeSubject(text)
        // As with grids, a share written in the text wins over the model's.
        if let written = writtenShare(text) { return .run(.resize(.share(written), app: subject)) }
        if size == "narrower" { return .run(.resize(.narrower, app: subject)) }
        if size == "wider" { return .run(.resize(.wider, app: subject)) }
        guard let share = ColumnShare.allCases.first(where: { $0.rawValue.lowercased() == size }) else {
            return .explain("Say how wide: wider, narrower, a third, half, two thirds or the whole screen.")
        }
        return .run(.resize(.share(share), app: subject))
    case "theme":
        guard let theme = askThemes.first(where: { $0.lowercased() == (fields["theme"] as? String)?.lowercased() })
        else { return .explain("Kolom has Light, Dark and Wallpaper themes.") }
        return .run(.theme(theme))
    case "undo": return .run(.undo)
    case "undoGrid":
        // Without a grid in the words, whatever came last is meant.
        let grid = text.isEmpty || text.range(of: #"\b(grid|terminals?)\b"#, options: [.regularExpression, .caseInsensitive]) != nil
        return .run(grid ? .undoGrid : .undo)
    case "checkMac": return .run(.check(writtenMacQuestion(text) ?? .slow))
    case "pause": return .run(.pause)
    case "guide": return .run(.guide)
    case "performance": return .run(.performance)
    default:
        return .explain("I can open, quit, hide and focus apps, close, move, reorder and resize windows, make Terminal grids, scroll, save setups and change the theme. Try “3×2 terminals on screen 2”.")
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
