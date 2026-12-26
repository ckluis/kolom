import Foundation

/// What is open, as Ask Kolom tells it to the on-device model: every window with a number
/// to answer with, so that "the text editors" or "my budget" can be understood from what
/// is really there instead of matched as words.
public struct AskDesk {
    public struct Window: Equatable {
        public var id: String
        public var app: String
        public var title: String
        /// What sort of app it is ("web browser"), when macOS or Kolom knows.
        public var kind: String
        public var screen: Int
        /// Of the screen's width.
        public var share: Double
        public init(id: String, app: String, title: String, kind: String = "", screen: Int = 1, share: Double = 0.5) {
            self.id = id
            self.app = app
            self.title = title
            self.kind = kind
            self.screen = screen
            self.share = share
        }
    }
    /// The request before this one, for "now make it bigger".
    public struct Earlier: Equatable {
        public var request: String
        public var result: String
        public var windows: [String]
        public init(request: String, result: String, windows: [String]) {
            self.request = request
            self.result = result
            self.windows = windows
        }
    }
    /// Screen by screen, left to right.
    public var windows: [Window]
    public var screens: [String]
    public var pointer: Int
    /// The window in use before the bar opened.
    public var inUse: String?
    public var setups: [String]
    public var earlier: Earlier?
    /// Installed apps that have no window here, to say so instead of guessing.
    public var closed: [String] = []
    /// The model reads at most this many; more would crowd out the request.
    public static let limit = 60

    public init(
        windows: [Window], screens: [String], pointer: Int, inUse: String? = nil, setups: [String] = [], earlier: Earlier? = nil
    ) {
        self.windows = Array(windows.prefix(Self.limit))
        self.screens = screens
        self.pointer = pointer
        self.inUse = inUse
        self.setups = setups
        self.earlier = earlier
    }
    /// Each window in words of its own, which the model answers with: it is far surer of
    /// "Slack: general" than of a number.
    public var labels: [String] {
        var seen: [String: Int] = [:]
        return windows.map { w in
            let title = shortTitle(w.title, limit: 60)
            let label = title.isEmpty || title == w.app ? w.app : "\(w.app): \(title)"
            seen[label, default: 0] += 1
            return seen[label]! == 1 ? label : "\(label) (\(seen[label]!))"
        }
    }
    public var text: String {
        let labels = labels
        var lines: [String] = []
        for (index, screen) in screens.enumerated() {
            lines.append("Windows on screen \(index + 1) (\(screen)), left to right:")
            let here = windows.indices.filter { windows[$0].screen == index + 1 }
            if here.isEmpty { lines.append("none") }
            for i in here { lines.append("- \(labels[i])\(windows[i].kind.isEmpty ? "" : " [\(windows[i].kind)]")") }
        }
        if let i = windows.firstIndex(where: { $0.id == inUse }) { lines.append("The window in use, “this window”, is \(labels[i]).") }
        if screens.count > 1 { lines.append("The user is at screen \(pointer).") }
        if !setups.isEmpty { lines.append("Saved setups: " + setups.joined(separator: ", ")) }
        if let earlier {
            let about = earlier.windows.compactMap { id in windows.firstIndex { $0.id == id }.map { labels[$0] } }
            lines.append(
                "Just before, the user asked “\(earlier.request)” and Kolom answered “\(earlier.result)”."
                    + (about.isEmpty ? "" : " “It” and “them” now mean: " + about.joined(separator: "; ") + "."))
        }
        return lines.joined(separator: "\n")
    }
}

/// The steps the model may choose. Fewer and plainer than Kolom's own commands: a small
/// model does better with a short list.
public let planActions = [
    "sideBySide", "stack", "tidy", "show", "moveToFront", "moveToEnd", "putBefore", "putAfter", "swap", "resize", "moveToScreen",
    "openApps", "closeWindows", "quitApps", "hideApps", "terminals", "showDesktop", "nextColumn", "previousColumn",
    "saveSetup", "openSetup", "theme", "undo", "redo", "pauseKolom", "help", "performance", "checkMac", "answer", "askBack",
]

/// The actions that are about particular windows.
public let planWindowActions: Set<String> = [
    "sideBySide", "stack", "show", "moveToFront", "moveToEnd", "putBefore", "putAfter", "swap", "resize", "moveToScreen", "closeWindows", "quitApps",
    "hideApps",
]

/// The action the model chose, put right where the words leave no doubt, with every field
/// they settle.
public func settle(_ chosen: String, _ text: String, desk: AskDesk) -> [String: Any] {
    var action = chosen
    let (named, unknown) = AskWords.named(text, in: desk)
    if AskWords.asks(text), !["checkMac", "openSetup", "help", "undo"].contains(action) { action = "answer" }
    var ids = named.isEmpty && (AskWords.points(text) || unknown.isEmpty) ? AskWords.implied(text, in: desk) : named
    let screen = AskWords.goal(text, displays: desk.screens.count) ?? AskWords.otherScreen(text, ids: ids, desk: desk) ?? writtenScreen(text, displays: desk.screens.count)
    if screen != nil, ["putBefore", "putAfter", "sideBySide", "moveToFront", "moveToEnd", "swap", "show"].contains(action),
        AskWords.has(text, #"\b(move|put|send|bring|throw|get|take|shift|drag)\b"#) { action = "moveToScreen" }
    if ["putBefore", "putAfter", "moveToFront", "swap", "show"].contains(action), named.count > 1,
        AskWords.has(text, #"\b(each other|one another|side by side|together)\b"#) { action = "sideBySide" }
    // Next to each other is not on top of each other.
    if action == "stack", named.count > 1, AskWords.has(text, #"\b(next to|beside|side by side)\b"#), !AskWords.has(text, #"\b(stack\w*|top|under\w*|above|below|column)\b"#) { action = "sideBySide" }
    // "Two terminals please" wants new ones; "the two terminals" are there.
    if AskWords.has(text, #"^\W*((give me|open|make|start|i need|i want|get me|launch)\s+)?(\d+|two|three|four|five|six|seven|eight|nine|ten|twelve)\s+(new |more )?(terminals?|shells?)\b"#) { action = "terminals" }
    // An app that is open is shown.
    if action == "openApps", !named.isEmpty, unknown.isEmpty, !AskWords.has(text, #"\b(new|another)\b"#) { action = "show" }
    if action == "saveSetup", !AskWords.has(text, #"\b(save|remember|store|keep|call|name)"#), !desk.setups.isEmpty { action = "openSetup" }
    // Closing has to be said.
    if ["closeWindows", "quitApps"].contains(action), !AskWords.closes(text) { action = screen != nil ? "moveToScreen" : "hideApps" }
    // "The code review" is not the code editor: some of its words are nowhere.
    if action == "show", !unknown.isEmpty { ids = [] }
    var step: [String: Any] = ["action": action]
    if let screen { step["screen"] = screen }
    if action == "resize", let size = AskWords.size(text) { step["size"] = size }
    if action == "terminals", let count = AskWords.count(text) { step["count"] = count }
    if action == "answer" { step["reply"] = AskWords.answer(text, ids: named, unknown: unknown, desk: desk) }
    if action == "hideApps", AskWords.keeps(text) {
        // Named or in use: what stays.
        if ids.isEmpty { ids = desk.inUse.map { [$0] } ?? [] }
        let kept = Set(desk.windows.filter { ids.contains($0.id) }.map(\.app))
        ids = desk.windows.filter { !kept.contains($0.app) }.map(\.id)
    }
    // Which moves and which stays put has to be told apart.
    let labels = desk.labels
    if ["putBefore", "putAfter", "swap"].contains(action) { return step }
    if planWindowActions.contains(action), !ids.isEmpty { step["windows"] = desk.windows.indices.filter { ids.contains(desk.windows[$0].id) }.map { labels[$0] } }
    return step
}

/// Checks the model's plan against what is open. A number that is no window, a missing
/// size or an unknown step becomes a question, never a guess.
public func resolvePlan(_ fields: [String: Any], text: String, desk: AskDesk) -> (actions: [AskAction], problem: String?) {
    let steps = (fields["steps"] as? [[String: Any]] ?? []).prefix(6)
    guard !steps.isEmpty else { return ([], "I did not understand that. Try saying it another way.") }
    var actions: [AskAction] = []
    for step in steps {
        switch resolveStep(step, text: text, alone: steps.count == 1, desk: desk) {
        case .run(let action): if actions.last != action { actions.append(action) }
        case .explain(let problem): return ([], problem)
        }
    }
    return (actions, nil)
}

private func resolveStep(_ step: [String: Any], text: String, alone: Bool, desk: AskDesk) -> AskOutcome {
    let action = step["action"] as? String ?? ""
    var seen = Set<Int>()
    let labels = desk.labels
    let ids = (step["windows"] as? [String] ?? []).compactMap { labels.firstIndex(of: $0) }.filter { seen.insert($0).inserted }.map { desk.windows[$0].id }
    let names = (step["names"] as? [String] ?? []).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
    let screen = (step["screen"] as? Int).flatMap { $0 == 0 ? nil : $0 } ?? writtenScreen(text, displays: desk.screens.count)
    if let screen, !(1...max(1, desk.screens.count)).contains(screen) {
        return .explain("There is no screen \(screen); this Mac has \(desk.screens.count).")
    }
    // Nothing named: the window in use.
    let meant = ids.isEmpty ? desk.inUse.map { [$0] } ?? [] : ids
    func need(_ ids: [String], _ then: ([String]) -> AskAction) -> AskOutcome {
        ids.isEmpty ? .explain("I could not tell which windows you mean. Name an app, or a word from a title.") : .run(then(ids))
    }
    let apps = names.isEmpty ? orderedApps(ids, desk) : names
    switch action {
    case "sideBySide", "stack":
        guard ids.count > 1 else {
            // "I need my to-do list" can sound like a group. One window is shown.
            if ids.count == 1, !AskWords.together(text) { return .run(.show(ids[0])) }
            return .explain(
                ids.isEmpty
                    ? "I found no open windows like that." : "Only one window fits that: \(called(ids[0], desk)). Which others should go with it?")
        }
        return .run(.gather(ids, stacked: action == "stack"))
    case "tidy": return .run(.tidy(display: screen))
    case "show": return ids.isEmpty ? .explain("I found no open window like that.") : .run(
            // "Open my browser" with three of its windows here: the one in use, or the first.
            ids.count > 1 && AskWords.plural(text) ? .gather(ids, stacked: false) : .show(ids.first { $0 == desk.inUse } ?? ids[0]))
    case "moveToFront": return need(meant) { .place($0, first: true) }
    case "moveToEnd": return need(meant) { .place($0, first: false) }
    case "putBefore", "putAfter", "swap":
        guard let other = (step["target"] as? String).flatMap({ labels.firstIndex(of: $0) }).map({ desk.windows[$0].id }),
            let who = meant.first(where: { $0 != other })
        else { return .explain("Which two windows do you mean? Try “put Slack before Safari”.") }
        if action != "swap", ids.contains(other), AskWords.together(text), !AskWords.has(text, #"\b(before|after|left|right|next to|beside) (of )?(the |my )?(?!each|one)\w+"#) { return .run(.gather(ids, stacked: false)) }
        return .run(action == "swap" ? .trade(who, other) : .put(meant.filter { $0 != other }, beside: other, after: action == "putAfter"))
    case "resize":
        let size = (step["size"] as? String ?? "").lowercased()
        let resize: ColumnResize
        if let written = writtenShare(text) {
            resize = .share(written)
        } else if size == "narrower" {
            resize = .narrower
        } else if size == "wider" {
            resize = .wider
        } else if let share = ColumnShare.allCases.first(where: { $0.rawValue.lowercased() == size }) {
            resize = .share(share)
        } else {
            return .explain("How wide should it be? Say wider, narrower, a third, half, two thirds or the whole screen.")
        }
        return need(meant) { .sizes($0, resize) }
    case "moveToScreen":
        guard let screen else { return .explain("Which screen should it go to?") }
        return need(meant) { .send($0, display: screen) }
    case "openApps":
        guard !names.isEmpty else { return ids.isEmpty ? .explain("Which app should I open?") : .run(.show(ids[0])) }
        return names.count > 10 ? .explain("I can open at most 10 apps at once.") : .run(.open(apps: names, display: screen))
    case "closeWindows": return need(meant) { .closeWindows($0) }
    case "quitApps": return apps.isEmpty ? .explain("Which apps should I quit?") : .run(.quit(apps: apps))
    case "hideApps": return apps.isEmpty ? .explain("Which apps should I hide?") : .run(.hide(apps: apps))
    case "terminals":
        var fields = step
        fields["action"] = "grid"
        if let size = writtenGridSize(text) { (fields["columns"], fields["rows"]) = (size.columns, size.rows) }
        fields["display"] = screen
        return resolveAsk(fields, text: text, displays: desk.screens.count, pointerDisplay: desk.pointer)
    case "showDesktop": return .run(.desktop(display: screen ?? desk.pointer))
    case "nextColumn", "previousColumn": return .run(.column(next: action == "nextColumn", display: screen ?? desk.pointer))
    case "saveSetup": return .run(.save(name: setupName(names.first ?? "")))
    case "openSetup": return .run(names.isEmpty ? .setups : .setUp(name: setupName(names[0])))
    case "theme":
        guard let theme = askThemes.first(where: { t in names.contains { $0.lowercased().contains(t.lowercased()) } || text.lowercased().contains(t.lowercased()) })
        else { return .explain("Kolom has Light, Dark and Wallpaper themes.") }
        return .run(.theme(theme))
    case "undo": return .run(.undo)
    case "redo": return .run(.redo)
    case "pauseKolom": return .run(.pause)
    case "help": return .run(.guide)
    case "performance": return .run(.performance)
    case "checkMac": return .run(.check(writtenMacQuestion(text) ?? .slow))
    case "answer", "askBack":
        let reply = (step["reply"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !reply.isEmpty else { return .explain("I did not understand that. Try saying it another way.") }
        return alone && action == "answer" ? .run(.answer(reply)) : .explain(reply)
    default: return .explain("I did not understand that. Try saying it another way.")
    }
}

private func orderedApps(_ ids: [String], _ desk: AskDesk) -> [String] {
    var seen = Set<String>()
    return ids.compactMap { id in desk.windows.first { $0.id == id }?.app }.filter { seen.insert($0).inserted }
}
private func called(_ id: String, _ desk: AskDesk) -> String {
    guard let w = desk.windows.first(where: { $0.id == id }) else { return "a window" }
    let title = shortTitle(w.title, limit: 32)
    return title.isEmpty || title == w.app ? w.app : "\(w.app) “\(title)”"
}
