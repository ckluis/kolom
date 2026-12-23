import Foundation

/// Closing, hiding and rearranging, read straight from the words. Apple's small model
/// confuses "before", "left" and "to the front", and these sentences have few shapes.
/// Nil leaves the request to the model.
public func writtenRequest(_ text: String) -> AskAction? {
    let polite = #"^(hey\s+)?(kolom\s+)?(please\s+|can you\s+|could you\s+|now\s+|also\s+)*"#
    let request = text.trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
        .replacingOccurrences(of: polite, with: "", options: [.regularExpression, .caseInsensitive])
        .replacingOccurrences(of: #"[\s,]+please$"#, with: "", options: [.regularExpression, .caseInsensitive])

    // Closing and hiding.
    if let found = groups(#"^(close|quit|exit|kill|shut down|hide)(?:\s+(.+))?$"#, request) {
        let hide = found[0].lowercased() == "hide"
        let what = found[1]
        if isThisWindow(what) { return hide ? nil : .closeWindow() }
        if groups(#"^(all|every\w*|the grid|that grid|the last grid|(the |my |these |all )*terminals|(the |my |these )*(windows|apps))\b"#, what) != nil {
            return nil
        }
        if !hide, let app = groups(#"^(.+?)(?:'s)?\s+window$"#, what) { return .closeWindow(app: appName(app[0])) }
        let apps = appList(what)
        return apps.isEmpty || apps.count > 10 ? nil : hide ? .hide(apps: apps) : .quit(apps: apps)
    }
    // Trading places.
    if let found = groups(#"^(?:swap|switch|trade)\s+(.+?)\s+(?:and|with|for)\s+(.+)$"#, request), !isThisWindow(found[1]) {
        return .reorder(app: subject(found[0]), .swap(app: appName(found[1])))
    }
    // A whole order.
    if let apps = writtenOrder(request) { return .order(apps: apps) }

    guard let found = groups(#"^(?:move|put|place|bring|send|stack|slide|shift)\s+(.+)$"#, request) else { return nil }
    let rest = found[0]
    let sides: [(String, Placement)] = [
        (#"(?:to\s+)?(?:the\s+)?left\s+of|before|in front of"#, .before),
        (#"(?:to\s+)?(?:the\s+)?right\s+of|after|next to|beside|behind"#, .after),
        (#"above|on top of|over"#, .above), (#"below|under|underneath|beneath"#, .below),
    ]
    for (words, side) in sides {
        if let pair = groups(#"^(.+?)\s+(?:"# + words + #")\s+(.+)$"#, rest), !isThisWindow(pair[1]), !namesSeveral(pair[0]) {
            return .reorder(app: subject(pair[0]), .beside(app: appName(pair[1]), side))
        }
    }
    let ends: [(String, Bool)] = [
        (#"(?:to\s+the\s+(?:very\s+)?(?:front|beginning|start|far left)|first|all the way (?:to the )?left)"#, true),
        (#"(?:to\s+the\s+(?:very\s+)?(?:end|back|far right)|last|all the way (?:to the )?right)"#, false),
    ]
    for (words, first) in ends {
        guard let who = groups(#"^(.+?)\s+"# + words + "$", rest) else { continue }
        if namesSeveral(who[0]) { return first ? .order(apps: appList(who[0])) : nil }
        return .reorder(app: subject(who[0]), first ? .first : .last)
    }
    if let step = groups(#"^(.+?)\s+(?:to the\s+|one\s+(?:step\s+)?)?(left|right|up|down)$"#, rest), !namesSeveral(step[0]),
        let direction = CarryDirection(rawValue: step[1].lowercased())
    { return .reorder(app: subject(step[0]), .step(direction)) }
    return nil
}

/// "Open Notes, then put it first" is two requests, each understood by itself: a
/// small model is far better at one thing at a time.
public func askSteps(_ text: String) -> [String] {
    // "Arrange Safari, then Notes" is one.
    if case .order = writtenRequest(text) { return [text] }
    let verbs = "open|launch|close|quit|hide|focus|move|put|show|make|swap|stack|go to|undo|pause"
    return text.replacingOccurrences(
        of: #"[,.;]?\s*\b(and\s+)?(then|after that)\b[,]?|;|[,.]?\s+and\s+(?=("# + verbs + #")\b)|[,.]\s+(?=("# + verbs + #")\b)"#,
        with: "\n", options: [.regularExpression, .caseInsensitive]
    ).split(separator: "\n").map { $0.trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters)) }
        .filter { !$0.isEmpty }
}

/// "it" in a later step is the app of the step before.
public func resolvePronoun(_ step: String, app: String?) -> String {
    guard let app else { return step }
    return step.replacingOccurrences(
        of: #"\bit\b"#, with: NSRegularExpression.escapedTemplate(for: app), options: [.regularExpression, .caseInsensitive])
}

/// The one app an action is about, for "it" in the next step.
public func askSubject(_ action: AskAction) -> String? {
    switch action {
    case .open(let apps, _), .hide(let apps): apps.count == 1 ? apps[0] : nil
    case .focus(let app): app
    case .move(let app, _), .resize(_, let app), .reorder(let app, _): app
    default: nil
    }
}

/// The app in "make the Notes window narrower"; nil for "make this wider".
func writtenResizeSubject(_ text: String) -> String? {
    let found = groups(
        #"\b(?:make|resize)\s+(.+?)\s+(?:to\s+)?(?:a |an |one |two|three|the (?:full|whole|entire)|\d|full|fill|half|quarter|third|wider|narrower|bigger|smaller|larger|take)"#, text)
    return found.flatMap { isThisWindow($0[0]) ? nil : appName($0[0]) }
}

/// Whether `text` really names this app. Empty text has nothing to compare with.
func mentions(_ text: String, app: String) -> Bool {
    if text.isEmpty { return true }
    let name = appWords(app)
    guard let first = name.first, !["this", "that", "it", "all", "every", "everything", "apps", "windows", "window", "screen"].contains(first)
    else { return false }
    return appWords(text).joined().contains(name.joined())
}

private func writtenOrder(_ request: String) -> [String]? {
    let filler = #"(?:(?:them|my|the|these|apps|windows|columns|as|like this|so|to|in this order|in the order|in order)\b[\s:,]*)*"#
    let list = groups(#"^(?:re-?order|re-?arrange|arrange|order|sort|line up)\s+"# + filler + "(.+)$", request)
        ?? groups(#"^put\s+.*?\bin (?:this|the) order[\s:,]+(.+)$"#, request)
    guard let list else { return nil }
    let apps = appList(list[0])
    return (2...10).contains(apps.count) ? apps : nil
}
private func isThisWindow(_ text: String) -> Bool {
    text.isEmpty || groups(#"^(this|it|that|((this|that|the|the current|the focused|my) (window|one|column)))$"#, text) != nil
}
private func subject(_ text: String) -> String? { isThisWindow(text) ? nil : appName(text) }
private func namesSeveral(_ text: String) -> Bool { appList(text).count > 1 }
private func appName(_ text: String) -> String {
    text.replacingOccurrences(of: #"^the\s+|\s+(app|window)$"#, with: "", options: [.regularExpression, .caseInsensitive])
        .trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: ",.!?")))
}
private func appList(_ text: String) -> [String] {
    let parts = text.replacingOccurrences(
        of: #"\s*,?\s*\b(and then|and|then)\b\s*|\s*[,&]\s*"#, with: "\n", options: [.regularExpression, .caseInsensitive])
    var seen = Set<String>()
    return parts.split(separator: "\n").map { appName(String($0)) }.filter { !$0.isEmpty && seen.insert($0.lowercased()).inserted }
}
/// The parts of a match, "" for one that took no part.
private func groups(_ pattern: String, _ text: String) -> [String]? {
    guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
        let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text))
    else { return nil }
    return (1..<max(1, match.numberOfRanges)).map { Range(match.range(at: $0), in: text).map { String(text[$0]) } ?? "" }
}
