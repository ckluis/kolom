import Foundation

/// A new window or tab of an app that is already open.
public enum NewPiece: String, Equatable {
    case window, tab, privateWindow
    public var name: String { self == .privateWindow ? "private window" : rawValue }
}

/// "Open a fresh Safari window", "new tab", "⌘T in Safari": read from the words, because
/// opening an app that is open only shows it. Nil when that is not what was asked.
public func writtenNew(_ text: String, desk: AskDesk) -> AskAction? {
    func has(_ pattern: String) -> Bool { AskWords.has(text, pattern) }
    let fresh = #"\b(brand new|new|fresh|blank|empty|another|extra|one more)\b"#
    // Something is done with a window that is there, or a page is asked for, which Kolom cannot open.
    if has(#"\b(move|put|swap|close|quit|hide|resize|stack|find|show|go to|where|which|what|with|side by side|next to|beside|wider|narrower|bigger|smaller|save|undo|called|named|window manager)\b|\b(the|my|that|this|those|these) (\w+ )?(new|fresh|blank|empty)\b|\bopen (this|that|it|them)\b|\w\.(com|org|net|io|dev)\b"#) { return nil }
    let key = groupsNew(#"(?:\b(?:cmd|command|control|ctrl)\b|⌘)[\s+-]*([nt])\b"#, text)?.lowercased()
    let ask = #"\b(open|make|start|launch|create|give|get|need|want|add|like)\b"#
    let word = groupsNew(#"\b(windows?|tabs?|instances?)\b"#, text)?.lowercased()
    guard key != nil || has(fresh) || (word != nil && has(ask) && has(#"\b(a|an)\b (\w+ ){0,3}(window|tab)\b"#)) else { return nil }
    let piece: NewPiece
    if let key { piece = key == "t" ? .tab : .window } else if has(#"\btabs?\b"#) { piece = .tab } else if has(#"\b(private|incognito)\b"#) { piece = .privateWindow } else { piece = .window }

    // What is left names the app.
    let rest = text.replacingOccurrences(
        of: fresh + #"|(?:\b(?:cmd|command|control|ctrl)\b|⌘)[\s+-]*[nt]\b|\b(windows?|tabs?|instances?|private|incognito|press|hit|do|aka|create|add|start|like|would|could|can|please|hey|kolom|some|session|copy)\b|\b(on|to) (screen|display|monitor) \w+"#,
        with: " ", options: [.regularExpression, .caseInsensitive])
    let (named, unknown) = AskWords.named(
        rest.replacingOccurrences(of: #"\b(three|four|five|six|seven|eight|nine|ten|\d+)\b"#, with: " ", options: [.regularExpression, .caseInsensitive]), in: desk)
    let count = max(1, min(10, (word?.hasSuffix("s") == true ? AskWords.count(rest) : nil) ?? 1))
    var ids = named
    if ids.isEmpty {
        if let closed = unknown.lazy.compactMap({ matchClosed($0, in: desk) }).first { return .open(apps: [closed], display: writtenScreen(text, displays: desk.screens.count)) }
        // "A fresh idea" names no app and no window.
        guard unknown.isEmpty, word != nil || key != nil, !AskWords.has(rest, #"\b(browser|terminal|editor)\b"#) else { return nil }
        ids = desk.inUse.map { [$0] } ?? []
        // A tab belongs to an app that has them: beside Claude or Slack the browser is meant.
        let tabbed = ["web browser", "terminal", "files", "text editor", "code editor"]
        if piece != .window, !desk.windows.contains(where: { ids.contains($0.id) && (piece == .tab ? tabbed : ["web browser"]).contains($0.kind) }),
            let browser = desk.windows.first(where: { $0.kind == "web browser" })
        { ids = [browser.id] }
    } else if !unknown.isEmpty { return nil }
    guard let id = ids.first(where: { $0 == desk.inUse }) ?? ids.first, let window = desk.windows.first(where: { $0.id == id }) else { return nil }
    // Terminal windows come as a grid, which places them.
    if piece == .window, key == nil, window.kind == "terminal" { return nil }
    return .new(piece, app: window.app, beside: id, count: count, display: piece == .tab ? nil : writtenScreen(text, displays: desk.screens.count))
}
private func groupsNew(_ pattern: String, _ text: String) -> String? {
    guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
        let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)), let range = Range(match.range(at: 1), in: text)
    else { return nil }
    return String(text[range])
}

/// An app's menu command, as Accessibility gives it. `plain`: ⌘ and the key alone.
public struct MenuCommand {
    public var title: String
    public var key: String
    public var plain: Bool
    public init(title: String, key: String, plain: Bool) {
        self.title = title
        self.key = key
        self.plain = plain
    }
}
/// The command that makes a new window or tab. ⌘N alone is not enough: in Mail and Slack it
/// writes a message. `english`: whether the titles can be read.
public func newCommand(_ piece: NewPiece, in menu: [MenuCommand], english: Bool = true) -> Int? {
    func find(_ pattern: String, key: String? = nil) -> Int? {
        menu.firstIndex { (key == nil || ($0.plain && $0.key.uppercased() == key)) && AskWords.has($0.title, pattern) && (piece == .privateWindow || !AskWords.has($0.title, "private|incognito")) }
    }
    switch piece {
    case .window:
        return find(#"^new\b.*\b(window|document)\b|^new…?$"#, key: "N") ?? find(#"^new\b.*\bwindow\b"#) ?? (english ? nil : find(".", key: "N"))
    case .tab: return find(#"\btab\b"#, key: "T") ?? find(#"^new\b.*\btab\b"#) ?? (english ? nil : find(".", key: "T"))
    case .privateWindow: return find(#"^new\b.*\b(private|incognito)\b"#)
    }
}
