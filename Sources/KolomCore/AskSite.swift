import Foundation

public struct AskSite: Equatable {
    public var name: String
    public var url: URL
    public init(name: String, url: URL) {
        self.name = name
        self.url = url
    }
}

/// "Open GitHub in a fresh Safari tab", "new tab with bbc.com": sites by address, or by name for
/// well-known ones. An unknown name is never guessed at: the wrong address can be somebody's trap.
public func writtenSite(_ text: String, desk: AskDesk) -> AskAction? {
    func has(_ pattern: String) -> Bool { AskWords.has(text, pattern) }
    let text = text.replacingOccurrences(of: #"\s+dot\s+(?=(com|org|net|io|dev|co|ai|app|edu|gov)\b)"#, with: ".", options: [.regularExpression, .caseInsensitive])
    guard !AskWords.asks(text), !has(#"^\W*(please |can you |could you )*(move|put|swap|close|quit|exit|kill|hide|resize|stack|make|save|undo|redo|find|tidy|clean|send|arrange|group|line)\b"#),
        has(#"\b(open|go to|load|visit|launch|start|show|pull up|bring up|take me to|get|give|want|need|tab|window)\b"#)
    else { return nil }
    // A tab or window that is not there yet, so nothing that is open can be meant.
    let old = has(#"\b(the|my|that|this|these|those) (\w+ ){0,2}(tabs?|windows?)\b"#)
    let fresh = !old && has(#"\b(new|fresh|blank|empty|another|extra|one more|separate|own|an?)\b (\w+ ){0,4}?(tabs?|windows?)\b"#)

    var rest = text
    var found: [(at: Int, site: AskSite)] = []
    func take(_ pattern: String, _ make: (String) -> AskSite?) {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) else { return }
        for match in regex.matches(in: rest, range: NSRange(rest.startIndex..., in: rest)).reversed() {
            guard let range = Range(match.range, in: rest), let site = make(String(rest[range])) else { continue }
            found.append((match.range.location, site))
            // Same length, so that the order they were said in stays known.
            rest.replaceSubrange(range, with: String(repeating: " ", count: match.range.length))
        }
    }
    take(#"(?<![\w@.])(https?://)?((([a-z0-9]([a-z0-9-]*[a-z0-9])?\.)+(com|org|net|io|dev|co|ai|app|edu|gov|me|tv|info|eu|uk|us|ca|de|fr|es|it|nl|be|ch|at|se|no|dk|fi|pl|pt|ie|in|jp|au|nz|br|mx|xyz|page|cloud|so|gg|fm))(:\d{2,5})?|(localhost|127\.0\.0\.1)(:\d{2,5})?)(?![\w@])(/[^\s,]*)?"#) { said in
        let said = said.trimmingCharacters(in: CharacterSet(charactersIn: ".,!?"))
        let bare = said.replacingOccurrences(of: "^https?://", with: "", options: [.regularExpression, .caseInsensitive])
        let local = AskWords.has(bare, #"^(localhost|127\.)"#)
        let written = said.lowercased().hasPrefix("http") ? said : (local ? "http://" : "https://") + bare
        return URL(string: written).map { AskSite(name: bare, url: $0) }
    }
    let addressed = !found.isEmpty
    for (name, address) in sites {
        take(#"\b"# + name.replacingOccurrences(of: " ", with: #"\s?"#) + #"\b(?!\s+(desktop|app)\b)"#) { _ in URL(string: "https://" + address).map { AskSite(name: name, url: $0) } }
    }
    let browsers = desk.windows.filter { $0.kind == "web browser" }
    let named = (Array(Set(browsers.map(\.app))) + desk.closed.filter { knownBrowsers.contains($0) })
        .sorted { ($0.count, $0) > ($1.count, $1) }
        .first { app in ([app] + app.split(separator: " ").map(String.init).filter { $0.count > 3 && !["Google", "Microsoft", "Browser"].contains($0) }).contains { AskWords.has(rest, #"\b(in|on|with|using|new|fresh|another|an?) (\w+ )?"# + NSRegularExpression.escapedPattern(for: $0) + #"\b"#) } }
    guard !found.isEmpty else {
        // "Open Acme in a new tab": saying so beats opening an empty one.
        guard fresh, let name = siteAsked(text), !name.isEmpty, case let known = AskWords.named(name, in: desk), known.ids.isEmpty, known.unknown.allSatisfy({ matchClosed($0, in: desk) == nil }), !known.unknown.isEmpty
        else { return nil }
        return .answer("I do not know the address of “\(name)”. Say it in full, with its ending, like “open example.com in a new tab”.")
    }
    let list = found.sorted { $0.at < $1.at }.map(\.site)
    if !fresh {
        // Something open or installed may be meant: "open Notion", "show the pull request on GitHub".
        for site in list where !addressed {
            let words = AskWords.words(site.name)
            if desk.windows.contains(where: { w in words.allSatisfy { AskWords.words(w.title + " " + w.app).contains($0) } }) || words.contains(where: { matchClosed($0, in: desk) != nil }) { return nil }
        }
        if addressed, desk.windows.contains(where: { w in list.contains { w.title.lowercased().contains($0.name.lowercased()) } }) { return nil }
        // Words left over are about something else: "open the GitHub budget".
        let other = rest.replacingOccurrences(of: named ?? "\u{0}", with: " ", options: .caseInsensitive)
        guard AskWords.words(other).allSatisfy({ siteFiller.contains($0) || named.map { app in AskWords.words(app) }?.contains($0) == true }) else { return nil }
    }
    if AskWords.has(rest, #"\b(private|incognito)\b"#) { return .answer("I can open a private window, but not a page in it. Say “open a private window”.") }
    let inUse = browsers.first { $0.id == desk.inUse }
    let window = named.map { app in inUse?.app == app ? inUse : browsers.first { $0.app == app } } ?? inUse ?? browsers.first
    let piece: NewPiece = fresh && AskWords.has(rest, #"\bwindows?\b"#) && !AskWords.has(rest, #"\btabs?\b"#) ? .window : .tab
    return .sites(Array(list.prefix(10)), piece, app: named ?? window?.app, beside: window?.id)
}
/// The words where a site would be named.
private func siteAsked(_ text: String) -> String? {
    let piece = #"(?:an?|another|its own|one more)\s+(?:\w+\s+){0,4}?(?:tab|window)"#
    for pattern in [#"\b(?:open|load|visit|go to|launch|pull up|show me|show)\s+(?:up\s+)?(.+?)\s+in\s+"# + piece, piece + #"\s+(?:with|to|for|at|on)\s+(.+)$"#] {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
            let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)), let range = Range(match.range(at: 1), in: text)
        else { continue }
        let name = String(text[range]).trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
        return AskWords.has(name, #"^(this|that|it|them|these|those|an?|the|my|screen|display|monitor)\b"#) ? nil : name
    }
    return nil
}
private let siteFiller: Set<String> = [
    "open", "go", "to", "load", "visit", "launch", "start", "show", "me", "pull", "bring", "up", "take", "get", "give", "want", "need", "i", "the", "a", "an", "in", "on", "my",
    "with", "using", "please", "and", "browser", "web", "site", "website", "page", "can", "could", "you", "hey", "kolom", "now", "for", "homepage", "home",
]
private let knownBrowsers: Set<String> = ["Safari", "Google Chrome", "Firefox", "Arc", "Brave Browser", "Microsoft Edge", "Vivaldi", "Opera", "Orion", "Zen", "Zen Browser", "DuckDuckGo"]
/// Longer names before the ones they contain.
private let sites: [(String, String)] = [
    ("Google Docs", "docs.google.com"), ("Google Sheets", "sheets.google.com"), ("Google Slides", "slides.google.com"), ("Google Drive", "drive.google.com"),
    ("Google Calendar", "calendar.google.com"), ("Google Maps", "maps.google.com"), ("Google Photos", "photos.google.com"), ("Google Meet", "meet.google.com"),
    ("Google News", "news.google.com"), ("Google Translate", "translate.google.com"), ("Gmail", "mail.google.com"), ("YouTube Music", "music.youtube.com"),
    ("YouTube", "www.youtube.com"), ("Google", "www.google.com"), ("GitHub", "github.com"), ("GitLab", "gitlab.com"), ("Stack Overflow", "stackoverflow.com"),
    ("Hacker News", "news.ycombinator.com"), ("Reddit", "www.reddit.com"), ("Wikipedia", "www.wikipedia.org"), ("Amazon", "www.amazon.com"), ("eBay", "www.ebay.com"),
    ("Netflix", "www.netflix.com"), ("Twitch", "www.twitch.tv"), ("Spotify", "open.spotify.com"), ("SoundCloud", "soundcloud.com"), ("LinkedIn", "www.linkedin.com"),
    ("Facebook", "www.facebook.com"), ("Instagram", "www.instagram.com"), ("Twitter", "x.com"), ("Bluesky", "bsky.app"), ("Threads", "www.threads.com"),
    ("TikTok", "www.tiktok.com"), ("Pinterest", "www.pinterest.com"), ("WhatsApp", "web.whatsapp.com"), ("Notion", "www.notion.so"), ("Figma", "www.figma.com"),
    ("Linear", "linear.app"), ("Trello", "trello.com"), ("Dropbox", "www.dropbox.com"), ("iCloud", "www.icloud.com"), ("Outlook", "outlook.live.com"),
    ("DuckDuckGo", "duckduckgo.com"), ("ChatGPT", "chatgpt.com"), ("Claude", "claude.ai"), ("Hugging Face", "huggingface.co"), ("npm", "www.npmjs.com"),
    ("Vercel", "vercel.com"), ("Cloudflare", "dash.cloudflare.com"), ("Product Hunt", "www.producthunt.com"), ("BBC", "www.bbc.com"), ("CNN", "www.cnn.com"),
    ("New York Times", "www.nytimes.com"), ("ESPN", "www.espn.com"), ("IMDb", "www.imdb.com"), ("PayPal", "www.paypal.com"), ("Zillow", "www.zillow.com"),
]
