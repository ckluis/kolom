import Foundation

/// The windows whose title fits what someone said: "the Kolom pull request" is the one
/// called "Keep every strip · Pull Request #42 · ckluis/kolom". Every word has to be there,
/// at least one of them in the title; the app's name counts too ("the Safari budget").
/// More than one is returned when they fit equally well.
public func matchTitles(_ words: String, in windows: [(id: String, app: String, title: String)]) -> [String] {
    let filler: Set<String> = [
        "the", "a", "an", "my", "this", "that", "window", "windows", "tab", "page", "one", "about", "with", "for", "of", "in", "on",
        "from", "called", "named", "titled", "where", "is", "and",
    ]
    let said = appWords(words)
    let wanted = said.filter { !filler.contains($0) }
    guard !wanted.isEmpty else { return [] }
    var best = 0
    var found: [String] = []
    for window in windows {
        let title = appWords(window.title), app = appWords(window.app)
        func has(_ word: String, _ list: [String]) -> Bool { list.contains { $0 == word || (word.count >= 3 && $0.hasPrefix(word)) } }
        guard wanted.allSatisfy({ has($0, title) || has($0, app) }), wanted.contains(where: { has($0, title) }) else { continue }
        // The very title, then the words side by side, then all of them somewhere.
        let run = " " + title.joined(separator: " ") + " "
        let score = title == said || title == wanted ? 3 : run.contains(" " + wanted.joined(separator: " ") + " ") ? 2 : 1
        if score > best {
            best = score
            found = []
        }
        if score == best { found.append(window.id) }
    }
    return found
}
/// A title short enough for a sentence.
public func shortTitle(_ title: String, limit: Int = 48) -> String {
    let line = title.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    return line.count <= limit ? line : line.prefix(limit - 1).trimmingCharacters(in: .whitespaces) + "…"
}
