import Foundation

/// Decides when someone talking to Ask Kolom has finished. Time is passed in,
/// so it holds no clock: `heard` gets every version of the words, `check` is
/// asked a few times a second.
public struct VoiceTurn {
    public enum Verdict: Equatable { case wait, submit, giveUp }
    /// Quiet after the last word that ends a request. Apple's transcriber reports about
    /// once a second while someone talks, so anything near one second cuts people off.
    public static let pause: TimeInterval = 1.6
    /// "Open Safari and…" is not finished: wait longer after such words.
    public static let longPause: TimeInterval = 3
    /// The microphone closes when nothing is said for this long.
    public static let patience: TimeInterval = 8

    public private(set) var words = ""
    private var changed: Date

    public init(started: Date) { changed = started }

    public mutating func heard(_ text: String, at time: Date) {
        // The transcriber ends the sentence a second after the last word; that is not speech.
        var text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        while let last = text.last, ".?!".contains(last) { text.removeLast() }
        guard text != words else { return }
        words = text
        changed = time
    }
    public func check(at time: Date) -> Verdict {
        let quiet = time.timeIntervalSince(changed)
        if words.isEmpty { return quiet >= Self.patience ? .giveUp : .wait }
        return quiet >= (Self.unfinished(words) ? Self.longPause : Self.pause) ? .submit : .wait
    }
    static func unfinished(_ text: String) -> Bool {
        if text.hasSuffix(",") { return true }
        let last = text.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }).last.map(String.init) ?? ""
        return [
            "and", "or", "with", "on", "to", "in", "by", "the", "a", "my", "this", "screen", "um", "uh", "open", "focus", "move",
            "show", "launch", "start", "as", "save", "find", "up", "most",
        ].contains(last)
    }
}

/// Speech can be misheard, and a room can be overheard. What closes something or
/// disturbs the whole desk waits for a yes when it was spoken; the text says what
/// will happen.
public func spokenNeedsYes(_ action: AskAction, window: String? = nil) -> String? {
    switch action {
    case .pause: "pause Kolom and put every window back"
    case .undoGrid: "undo the last grid"
    case .grid(let columns, let rows, _) where columns * rows > 12: "open \(columns * rows) Terminal windows"
    case .quit(let apps): "quit \(spokenList(apps))"
    case .closeWindows(let ids): "close \(ids.count == 1 ? "this window" : "\(ids.count) windows")"
    case .closeWindow(let app): app.map { "close the \($0) window" } ?? "close this window" + (window.map { " (\($0))" } ?? "")
    default: alwaysNeedsYes(action)
    }
}
/// What cannot be taken back and may not be what was meant, however it was asked for.
public func alwaysNeedsYes(_ action: AskAction) -> String? {
    switch action {
    case .closeWindows(let ids) where ids.count > 1: "close \(ids.count) windows"
    case .save(let name, true): "replace the setup “\(name)” with what is open now"
    case .forget(let name): "delete the setup “\(name)”"
    case .closeTitled(_, let title): "close “\(title)”"
    default: nil
    }
}

/// The answer to such a question. Only a bare yes counts; other words are a new request.
public enum SpokenAnswer { case yes, no }
public func spokenAnswer(_ text: String) -> SpokenAnswer? {
    let words = text.lowercased().split(whereSeparator: { !$0.isLetter }).joined(separator: " ")
    if ["yes", "yes please", "yep", "yeah", "do it", "go ahead", "confirm", "ok", "okay", "sure"].contains(words) { return .yes }
    if ["no", "nope", "no thanks", "cancel", "stop", "never mind", "nevermind", "don t"].contains(words) { return .no }
    return nil
}

public func spokenList(_ names: [String]) -> String {
    names.count < 3 ? names.joined(separator: " and ") : names.dropLast().joined(separator: ", ") + " and " + names.last!
}

/// The installed app a person means by `name`: "Chrome" is Google Chrome, "VS Code"
/// is Visual Studio Code, and "commux", as speech may write it, is cmux. Nil when
/// nothing fits or a loose match fits several.
public func matchApp(_ name: String, in installed: [String]) -> String? {
    let wanted = appWords(name)
    let joined = wanted.joined()
    guard !joined.isEmpty else { return nil }
    func shortest(_ names: [String]) -> String? { names.min { ($0.count, $0) < ($1.count, $1) } }
    let apps = installed.map { (name: $0, words: appWords($0)) }
    if let same = shortest(apps.filter { $0.words.joined() == joined }.map(\.name)) { return same }
    // Every word asked for is a word of the name: "Chrome", "Activity".
    if let part = shortest(apps.filter { Set(wanted).isSubset(of: $0.words) }.map(\.name)) { return part }
    if joined.count >= 3, let start = shortest(apps.filter { $0.words.joined().hasPrefix(joined) }.map(\.name)) { return start }
    // Initials for the first words: "VS Code".
    if joined.count >= 3,
        let initials = shortest(
            apps.filter { app in
                (2..<max(2, app.words.count + 1)).contains { count in
                    app.words.prefix(count).compactMap(\.first).map(String.init).joined()
                        + app.words.dropFirst(count).joined() == joined
                }
            }.map(\.name))
    { return initials }
    // Spelled by ear: the same consonants in the same order, and only one such app.
    let sound = consonants(joined)
    let alike = apps.filter { sound.count >= 3 && consonants($0.words.joined()) == sound }
    return alike.count == 1 ? alike[0].name : nil
}

func appWords(_ name: String) -> [String] {
    var words = name.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).lowercased()
        .split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
    if words.last == "app", words.count > 1 { words.removeLast() }
    if words.first == "the", words.count > 1 { words.removeFirst() }
    return words
}

private func consonants(_ word: String) -> String {
    var result = ""
    for letter in word where !"aeiouy".contains(letter) && result.last != letter { result.append(letter) }
    return result
}
