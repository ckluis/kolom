import Foundation

/// Which open windows a request names, read from its words against what is open. The
/// on-device model is good at what someone wants and poor at listing windows, so it is
/// only asked which ones when the words themselves do not say.
public enum AskWords {
    /// What people call kinds of app, and the kinds they mean.
    private static let kinds: [(words: [String], kinds: [String])] = [
        (["browser", "web browser", "web page", "website"], ["web browser"]),
        (["text editor", "text file", "text document"], ["text editor"]),
        (["editor"], ["text editor", "code editor"]),
        (["code editor", "code", "coding", "ide", "source code"], ["code editor"]),
        (["terminal", "shell", "console", "command line"], ["terminal"]),
        (["chat", "messenger", "messaging", "messages", "conversation"], ["chat"]),
        (["mail", "email", "e mail", "inbox"], ["email"]),
        (["music", "music player", "song"], ["music"]),
        (["video", "movie"], ["video"]),
        (["notes", "note app"], ["notes"]),
        (["calendar", "schedule"], ["calendar"]),
        (["photo", "picture", "image"], ["photos"]),
        (["spreadsheet"], ["spreadsheet"]),
        (["presentation", "slide deck", "slides"], ["presentation"]),
        (["word processor"], ["word processor", "text editor"]),
        (["design app", "drawing app"], ["design"]),
        (["call", "meeting", "video call"], ["calls"]),
        (["game"], ["game"]),
    ]
    /// Titles that give a page's kind away, whatever app shows it.
    private static let titleKinds: [(String, String)] = [
        ("google sheets", "spreadsheet"), (".xlsx", "spreadsheet"), (".numbers", "spreadsheet"), (".csv", "spreadsheet"), ("youtube", "video"),
        ("google slides", "presentation"), (".key", "presentation"), (".pptx", "presentation"), ("google calendar", "calendar"), ("gmail", "email"),
    ]
    /// What each kind is for, spelled out: the on-device model judges a description by it.
    public static func use(_ window: AskDesk.Window) -> String {
        let title = window.title.lowercased()
        let kind = window.kind == "web browser" ? titleKinds.first { title.contains($0.0) }?.1 ?? window.kind : window.kind
        let uses = [
            "web browser": "a web page, about what its title says", "text editor": "writing plain text", "code editor": "programming, writing code",
            "terminal": "typing commands, programming, running servers", "chat": "messages, talking to people and colleagues", "email": "messages, letters, writing to people",
            "music": "plays sound, music, entertainment", "podcasts": "plays sound, entertainment", "video": "plays video and sound, entertainment",
            "notes": "writing notes, about what its title says", "calendar": "appointments, planning", "photos": "pictures", "spreadsheet": "tables and numbers",
            "presentation": "slides, presenting", "word processor": "writing documents", "design": "drawing, designing", "files": "files and folders",
            "calls": "calls, meetings, makes sound", "game": "playing, entertainment, makes sound", "developer tool": "programming", "AI assistant": "asking an AI",
        ]
        return uses[kind] ?? kind
    }
    /// Of well-known apps; macOS's own category, passed in, fills in the rest.
    public static func kind(bundleID: String, category: String?) -> String {
        let known: [(String, String)] = [
            ("com.apple.safari", "web browser"), ("com.google.chrome", "web browser"), ("org.mozilla.", "web browser"), ("company.thebrowser", "web browser"),
            ("com.brave.", "web browser"), ("com.microsoft.edgemac", "web browser"), ("com.vivaldi", "web browser"), ("com.operasoftware", "web browser"),
            ("com.kagi.", "web browser"), ("app.zen-browser", "web browser"), ("com.duckduckgo.macos", "web browser"),
            ("com.apple.textedit", "text editor"), ("com.barebones.", "text editor"), ("com.coteditor", "text editor"), ("com.sublimetext", "code editor"),
            ("com.microsoft.vscode", "code editor"), ("com.todesktop.", "code editor"), ("dev.zed.", "code editor"), ("com.apple.dt.xcode", "code editor"),
            ("com.jetbrains.", "code editor"), ("com.panic.nova", "code editor"), ("com.apple.terminal", "terminal"), ("com.googlecode.iterm2", "terminal"),
            ("com.cmuxterm", "terminal"), ("com.mitchellh.ghostty", "terminal"), ("dev.warp", "terminal"), ("net.kovidgoyal.kitty", "terminal"),
            ("com.github.wez.wezterm", "terminal"), ("com.tinyspeck.slackmacgap", "chat"), ("com.apple.mobilesms", "chat"), ("com.hnc.discord", "chat"),
            ("com.microsoft.teams", "chat"), ("net.whatsapp", "chat"), ("ru.keepcoder.telegram", "chat"), ("org.whispersystems", "chat"),
            ("com.apple.mail", "email"), ("com.microsoft.outlook", "email"), ("com.readdle.", "email"), ("com.apple.music", "music"), ("com.spotify", "music"),
            ("com.apple.podcasts", "podcasts"), ("com.apple.tv", "video"), ("com.apple.quicktimeplayer", "video"), ("org.videolan", "video"),
            ("com.apple.notes", "notes"), ("com.apple.stickies", "notes"), ("md.obsidian", "notes"), ("notion.id", "notes"), ("net.shinyfrog.bear", "notes"),
            ("com.apple.ical", "calendar"), ("com.apple.photos", "photos"), ("com.apple.iwork.numbers", "spreadsheet"), ("com.microsoft.excel", "spreadsheet"),
            ("com.apple.iwork.keynote", "presentation"), ("com.microsoft.powerpoint", "presentation"), ("com.apple.iwork.pages", "word processor"),
            ("com.microsoft.word", "word processor"), ("com.figma", "design"), ("com.apple.finder", "files"), ("us.zoom", "calls"), ("com.apple.facetime", "calls"),
            ("com.anthropic.claude", "AI assistant"), ("com.openai.", "AI assistant"), ("com.apple.preview", "documents and pictures"),
        ]
        let id = bundleID.lowercased()
        if let found = known.first(where: { id.hasPrefix($0.0) }) { return found.1 }
        switch category?.replacingOccurrences(of: "public.app-category.", with: "") {
        case "developer-tools"?: return "developer tool"
        case "music"?: return "music"
        case "video"?: return "video"
        case "photography"?: return "photos"
        case "graphics-design"?: return "design"
        case "social-networking"?: return "chat"
        case let other? where other.hasSuffix("games"): return "game"
        case let other?: return other.replacingOccurrences(of: "-", with: " ")
        case nil: return ""
        }
    }

    private static let filler: Set<String> = [
        "the", "a", "an", "my", "this", "that", "these", "those", "it", "them", "all", "every", "both", "window", "app", "tab", "page", "one", "two",
        "put", "move", "show", "open", "make", "close", "quit", "hide", "bring", "take", "get", "give", "find", "go", "see", "want", "need", "let", "have",
        "i", "me", "you", "we", "to", "of", "on", "in", "at", "for", "with", "and", "or", "from", "up", "down", "out", "off", "by", "as", "is", "are",
        "so", "just", "please", "can", "could", "now", "next", "other", "each", "beside", "side", "together", "left", "right", "first", "last", "front",
        "end", "start", "top", "screen", "display", "monitor", "main", "half", "third", "quarter", "full", "big", "bigger", "small", "smaller", "wide",
        "wider", "narrower", "bit", "little", "everything", "except", "only", "but", "about", "thing", "instead", "then", "after", "before", "above",
        "below", "new", "file", "stuff", "work", "layout", "setup", "keep", "where", "what", "which", "how", "many", "let", "read", "arrange", "row", "group", "jump", "line", "stack", "send", "throw", "done", "room", "look", "list",
        "please", "focus", "launch", "both", "same", "time", "again", "off", "away", "over", "under", "near", "around", "between", "someth", "anyth", "s", "m", "d", "re", "ll", "t",
        "do", "possible", "back", "else", "like", "still", "there", "here", "way", "use", "using", "not", "don",
    ]
    static func stem(_ word: String) -> String {
        if word.count > 4, word.hasSuffix("ies") { return word.dropLast(3) + "y" }
        return word.count > 3 && word.hasSuffix("s") && !word.hasSuffix("ss") ? String(word.dropLast()) : word
    }
    static func words(_ text: String) -> [String] {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).lowercased()
            .split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map { stem(String($0)) }
    }
    private static func range(of phrase: [String], in words: [String]) -> Range<Int>? {
        guard !phrase.isEmpty, phrase.count <= words.count else { return nil }
        return (0...(words.count - phrase.count)).first { Array(words[$0..<$0 + phrase.count]) == phrase }.map { $0..<$0 + phrase.count }
    }

    /// The windows named, by app, kind of app or title words, in strip order. Words that
    /// describe the same window narrow each other ("the Safari budget"); others add up
    /// ("my code and the terminals"). Second: the words that named nothing open.
    public static func named(_ text: String, in desk: AskDesk) -> (ids: [String], unknown: [String]) {
        // "Pull up Slack" is not about a pull request.
        let text = text.replacingOccurrences(of: #"\b(pull|bring|open|line|call) up\b"#, with: "", options: [.regularExpression, .caseInsensitive])
        if has(text, #"\b(all|every|everything)\b"#), let from = groupScreen(text) {
            return (desk.windows.filter { $0.screen == from }.map(\.id), [])
        }
        var rest = words(text)
        var sets: [Set<String>] = []
        func take(_ range: Range<Int>, _ ids: [String]) {
            for i in range { rest[i] = "" }
            sets.append(Set(ids))
        }
        // Whole app names, the longest first, then a word of one: "Code", "Chrome".
        for app in Set(desk.windows.map(\.app)).sorted(by: { ($0.count, $0) > ($1.count, $1) }) {
            if let r = range(of: words(app), in: rest) { take(r, desk.windows.filter { $0.app == app }.map(\.id)) }
        }
        let phrases = kinds.flatMap { row in row.words.map { (words: words($0), kinds: row.kinds) } }.sorted { $0.words.count > $1.words.count }
        for (phrase, kinds) in phrases {
            guard let r = range(of: phrase, in: rest) else { continue }
            var ids = desk.windows.filter { kinds.contains($0.kind) }.map(\.id)
            if ids.isEmpty || kinds.contains("video") || kinds.contains("spreadsheet") {
                ids += desk.windows.filter { w in titleKinds.contains { kinds.contains($0.1) && w.title.lowercased().contains($0.0) } }.map(\.id)
            }
            // The words may also be in a title: "notes.txt" for "the notes".
            ids += desk.windows.filter { range(of: phrase, in: words($0.title)) != nil }.map(\.id)
            if !ids.isEmpty { take(r, ids) }
        }
        // "To-do" for todo.txt, "Face Time" for FaceTime.
        for i in rest.indices.dropLast() where !rest[i].isEmpty && !rest[i + 1].isEmpty {
            let joined = rest[i] + rest[i + 1]
            let ids = desk.windows.filter { words($0.title).contains(joined) || words($0.app).contains(joined) }.map(\.id)
            // "Whatever has to do with travel" is no to-do list.
            if joined == "todo", has(text, #"\bto do (with|about|now|it|that|this|here)\b"#) { continue }
            if joined.count > 3, !ids.isEmpty { take(i..<i + 2, ids) }
        }
        for i in rest.indices where rest[i].count > 2 && !filler.contains(rest[i]) {
            let word = rest[i]
            let titled = desk.windows.filter { words($0.title).contains(word) }
            let apps = desk.windows.filter { words($0.app).contains(word) }
            if !titled.isEmpty || !apps.isEmpty { take(i..<i + 1, (titled + apps).map(\.id)) }
        }
        var merged: [Set<String>] = []
        for set in sets {
            if let i = merged.firstIndex(where: { !$0.isDisjoint(with: set) }) { merged[i].formIntersection(set) } else { merged.append(set) }
        }
        let all = merged.reduce(into: Set<String>()) { $0.formUnion($1) }
        return (desk.windows.map(\.id).filter(all.contains), rest.filter { $0.count > 2 && !filler.contains($0) })
    }
    /// "Everything on screen 2", said of where windows are and not of where they go.
    static func groupScreen(_ text: String) -> Int? {
        guard let r = text.range(of: #"\b(windows?|everything|all|apps) (that is |that are )?(on|from) (screen|display|monitor) (\d|one|two|three|four)\b"#, options: [.regularExpression, .caseInsensitive])
        else { return nil }
        return writtenScreen(String(text[r]), displays: 9)
    }
    /// "To screen 1", even when the sentence also says where from.
    static func goal(_ text: String, displays: Int) -> Int? {
        guard let r = text.range(of: #"\b(to|onto|over to) (the )?(\w+ )?(screen|display|monitor)( (\d|one|two|three|four))?\b"#, options: [.regularExpression, .caseInsensitive]) else { return nil }
        return writtenScreen(String(text[r]), displays: displays)
    }
    static func has(_ text: String, _ pattern: String) -> Bool { text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil }

    /// The windows "it", "them", "this" or nothing at all stand for.
    public static func implied(_ text: String, in desk: AskDesk) -> [String] {
        let known = desk.earlier?.windows.filter { id in desk.windows.contains { $0.id == id } } ?? []
        let this = has(text, #"\bthis\b"#) && !has(text, #"\b(it|them|those|these|that)\b"#)
        return known.isEmpty || this ? desk.inUse.map { [$0] } ?? [] : known
    }
    /// Whether the request points at windows without naming any: "make it bigger".
    public static func points(_ text: String) -> Bool {
        // Not the "that" of "everything that makes noise".
        let text = text.replacingOccurrences(
            of: #"\b(\w*thing|things|all|ones?|windows?|apps?|stuff|those|these) that\b(?=\s+\w+)"#, with: "", options: [.regularExpression, .caseInsensitive])
        return has(text, #"\b(it|them|this|that|those|these)\b"#)
    }
    /// "Hide everything except Slack", "only show my code": the windows named are the ones to keep.
    public static func keeps(_ text: String) -> Bool {
        has(text, #"\b(except|but|only|just|other than|besides|apart from|everything else|all else|concentrate|focus)\b"#)
    }
    /// "The other screen", for windows that are all on one of two.
    public static func otherScreen(_ text: String, ids: [String], desk: AskDesk) -> Int? {
        guard has(text, #"\b(other|another|second|next|off (this|the|my)) (screen|display|monitor)\b"#) else { return nil }
        let now = Set(desk.windows.filter { ids.contains($0.id) }.map(\.screen))
        guard desk.screens.count > 1 else { return nil }
        if has(text, #"\bsecond\b"#) { return 2 }
        let from = now.count == 1 ? now.first! : desk.pointer
        return desk.screens.count == 2 ? 3 - from : nil
    }
    /// A question about what is open, not a request to do something.
    public static func asks(_ text: String) -> Bool {
        has(text, #"^\W*(what|which|how many|how much|is|are|do i have|does|did|have i|am i)\b"#)
    }
    static func together(_ text: String) -> Bool {
        has(text, #"\b(each other|one another|side by side|together|line up|compare|group|gather|next to|beside|stack|both)\b"#)
    }
    /// Several are asked for: "my browsers", "all the Safari windows".
    static func plural(_ text: String) -> Bool {
        if has(text, #"\b(all|every|everything|both|windows|two|three|four|\d+)\b"#) || together(text) { return true }
        let singles = Set(kinds.flatMap(\.words).map(stem))
        return text.lowercased().split(whereSeparator: { !$0.isLetter }).map(String.init).contains { stem($0) != $0 && singles.contains(stem($0)) }
    }
    static func closes(_ text: String) -> Bool {
        has(text, #"\b(clos\w+|quit\w*|kill\w*|exit|shut|end|stop|get rid|done with|finished with|(don.?t|no longer) need|dismiss|throw away|trash)\b"#)
    }
    /// The size in the words, as the model would give it.
    public static func size(_ text: String) -> String? {
        if let share = writtenShare(text) { return share.rawValue }
        if has(text, #"\b(as (big|wide|large) as|maximi[sz]e\w*|full|fullscreen|whole (screen|width)|fill (the|my) screen|huge|blow \w*( \w+)* ?up|blow up)\b"#) { return "Full" }
        if has(text, #"\b(smaller|narrower|shrink|thinner|less (room|space)|tighter)\b"#) { return "Narrower" }
        if has(text, #"\b(bigger|larger|wider|enlarge|grow|expand|more (room|space)|widen)\b"#) { return "Wider" }
        return nil
    }
    /// For when the model declines to answer, which it does now and then for no good reason.
    public static func likelyAction(_ text: String) -> String? {
        if asks(text) { return "answer" }
        let shapes: [(String, String)] = [
            (#"\b(close)\b"#, "closeWindows"), (#"\b(quit|kill|exit)\b"#, "quitApps"), (#"\bhide\b"#, "hideApps"),
            (#"\b(stack|on top of)\b"#, "stack"), (#"\b(each other|side by side|together|line up|compare)\b"#, "sideBySide"),
            (#"\b(screen|display|monitor) (\d|one|two|three)\b|\bother (screen|display|monitor)\b"#, "moveToScreen"),
            (#"\b(tidy|clean|organi[sz]e|sort)\b"#, "tidy"), (#"\b(undo|back)\b"#, "undo"),
        ]
        if let found = shapes.first(where: { has(text, $0.0) }) { return found.1 }
        if size(text) != nil { return "resize" }
        return has(text, #"\b(show|find|go to|where|bring up|take me)\b"#) ? "show" : nil
    }
    public static func count(_ text: String) -> Int? {
        let numbers = ["one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven", "twelve"]
        for word in text.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init) {
            if let n = Int(word) ?? numbers.firstIndex(of: word).map({ $0 + 1 }) { return n }
        }
        return nil
    }

    /// The answer to "what is open?", "how many browser windows?" or "is my list open?",
    /// made of the list itself, so that it is true.
    public static func answer(_ text: String, ids: [String], unknown: [String], desk: AskDesk) -> String {
        let screen = writtenScreen(text, displays: desk.screens.count)
        var windows = desk.windows.filter { ids.isEmpty || ids.contains($0.id) }
        if let screen { windows.removeAll { $0.screen != screen } }
        let place = screen.map { " on screen \($0)" } ?? ""
        guard !windows.isEmpty, !(ids.isEmpty && !unknown.isEmpty && has(text, #"^\W*(is|are|do i have)\b"#)) else {
            return ids.isEmpty && screen != nil ? "Nothing is open\(place)." : "No, I see no window like that\(place)."
        }
        var apps: [(name: String, count: Int)] = []
        for w in windows {
            if let i = apps.firstIndex(where: { $0.name == w.app }) { apps[i].count += 1 } else { apps.append((w.app, 1)) }
        }
        if ids.isEmpty || windows.count > 4 {
            let list = apps.map { $0.count > 1 ? "\($0.name) (\($0.count))" : $0.name }
            return "\(windows.count) window\(windows.count == 1 ? " is" : "s are") open\(place): \(spokenList(list))."
        }
        let list = windows.map { w in
            let title = shortTitle(w.title, limit: 40)
            return (title.isEmpty || title == w.app ? w.app : "\(w.app) “\(title)”") + (desk.screens.count > 1 && screen == nil ? " on screen \(w.screen)" : "")
        }
        return "\(windows.count == 1 ? "Yes, one" : String(windows.count))\(place): \(spokenList(list))."
    }
}

/// A request in one of the plain shapes writtenRequest reads, when every app it names is
/// open: "put Slack before Safari" needs no model. Given in window ids. Nil leaves it to the model.
public func sureRequest(_ text: String, desk: AskDesk) -> AskAction? {
    let polite = text.replacingOccurrences(of: #"^\W*(no|nah|oh|ok|okay|actually|wait|hey|oops|and|so)\b[\s,]*"#, with: "", options: [.regularExpression, .caseInsensitive])
    if let site = writtenSite(polite, desk: desk) { return site }
    if let new = writtenNew(polite, desk: desk) { return new }
    guard let action = writtenRequest(polite) else { return nil }
    let apps = Array(Set(desk.windows.map(\.app)))
    /// An app with one window here, or the one in use of several.
    func one(_ name: String?) -> String? {
        guard let name else { return AskWords.implied(text, in: desk).first }
        guard let app = matchApp(name, in: apps), AskWords.words(name).allSatisfy({ AskWords.words(app).contains($0) }) else { return nil }
        let ids = desk.windows.filter { $0.app == app }.map(\.id)
        return ids.count == 1 ? ids[0] : ids.first { $0 == desk.inUse }
    }
    func all(_ names: [String]) -> [String]? {
        let found = names.compactMap { name in matchApp(name, in: apps).flatMap { app in AskWords.words(name).allSatisfy { AskWords.words(app).contains($0) } ? app : nil } }
        return found.count == names.count ? found : nil
    }
    switch action {
    case .undo, .redo, .save, .setUp, .setups, .forget, .check: return action
    case .quit(let names): return all(names).map { .quit(apps: $0) }
    case .hide(let names): return all(names).map { .hide(apps: $0) }
    case .closeWindow(let app): return one(app).map { .closeWindows([$0]) }
    case .focus(let app): return one(app).map { .show($0) }
    case .reorder(let app, let place):
        guard let id = one(app) else { return nil }
        switch place {
        case .first: return .place([id], first: true)
        case .last: return .place([id], first: false)
        case .step: return app == nil ? action : nil
        case .swap(let other): return one(other).flatMap { $0 == id ? nil : .trade(id, $0) }
        case .beside(let other, let side) where side == .before || side == .after:
            return one(other).flatMap { $0 == id ? nil : .put([id], beside: $0, after: side == .after) }
        case .beside(let other, let side):
            guard let target = one(other), target != id else { return nil }
            return .gather(side == .above ? [id, target] : [target, id], stacked: true)
        }
    default: return nil
    }
}
/// The windows an action is about, for "it" in the next request.
public func askWindows(_ action: AskAction) -> [String]? {
    switch action {
    case .gather(let ids, _), .place(let ids, _), .put(let ids, _, _), .sizes(let ids, _), .send(let ids, _): ids
    case .show(let id): [id]
    case .trade(let a, let b): [a, b]
    default: nil
    }
}
/// An installed app with no window here that a word names outright.
public func matchClosed(_ word: String, in desk: AskDesk) -> String? {
    desk.closed.first { AskWords.words($0) == [word] || (word.count > 4 && AskWords.words($0).contains(word)) }
}
/// Windows in few words: "2 TextEdit windows", "Slack and Mail".
public func windowNames(_ apps: [String]) -> String {
    var counts: [(name: String, count: Int)] = []
    for app in apps {
        if let i = counts.firstIndex(where: { $0.name == app }) { counts[i].count += 1 } else { counts.append((app, 1)) }
    }
    if counts.count > 4 { return "\(apps.count) windows" }
    return spokenList(counts.map { $0.count == 1 ? $0.name : "\($0.count) \($0.name) windows" })
}
