import Foundation
import KolomCore

/// What Ask Kolom makes of a request without the on-device model: the windows the words
/// name, the plan the model gave checked against what is open, and the layouts that follow.
func planChecks() {
    func window(_ id: String, _ app: String, _ title: String, _ kind: String, _ screen: Int = 1) -> AskDesk.Window {
        .init(id: id, app: app, title: title, kind: kind, screen: screen)
    }
    var desk = AskDesk(
        windows: [
            window("budget", "Safari", "Budget 2026 – Google Sheets", "web browser"), window("pull", "Safari", "Pull Request #42 · kolom", "web browser"),
            window("notes", "TextEdit", "notes.txt", "text editor"), window("todo", "TextEdit", "todo.txt", "text editor"),
            window("slack", "Slack", "general", "chat"), window("code", "Visual Studio Code", "main.swift — kolom", "code editor", 2),
            window("server", "Terminal", "server — npm run dev", "terminal", 2), window("shell", "Terminal", "~ — zsh", "terminal", 2),
        ], screens: ["One", "Two"], pointer: 1, inUse: "slack", setups: ["Writing"])
    desk.closed = ["Calendar", "Adobe Photoshop 2026"]
    for (text, ids) in [
        ("move all the text editors next to each other", ["notes", "todo"]), ("all my TextEdit windows", ["notes", "todo"]),
        ("group the browsers", ["budget", "pull"]), ("the Safari budget", ["budget"]), ("my spreadsheet", ["budget"]),
        ("my code and the terminals", ["code", "server", "shell"]), ("the dev server window", ["server"]), ("my to-do list", ["todo"]),
        ("pull up slack", ["slack"]), ("take me to the pull request", ["pull"]), ("everything on screen 2", ["code", "server", "shell"]),
        ("everything about kolom", ["pull", "code"]), ("my trip", []), ("make it bigger", []),
    ] { XCTAssertEqual(AskWords.named(text, in: desk).ids, ids) }

    XCTAssertEqual(AskWords.named("close whatever is to do with travel", in: desk).ids, [])
    XCTAssertTrue(!AskWords.points("quit everything that makes noise") && AskWords.points("close that") && AskWords.points("make that window bigger"))
    XCTAssertEqual(AskWords.use(window("v", "Safari", "lofi beats – YouTube", "web browser")), "plays video and sound, entertainment")
    // "It" is what was just asked about; "this" is the window in use.
    XCTAssertEqual(AskWords.implied("make it bigger", in: desk), ["slack"])
    var later = desk
    later.earlier = .init(request: "text editors side by side", result: "done", windows: ["notes", "todo", "gone"])
    XCTAssertEqual(AskWords.implied("make them bigger", in: later), ["notes", "todo"])
    XCTAssertEqual(AskWords.implied("close this", in: later), ["slack"])

    // No model for plain requests about apps that are open, and never a guess for others.
    XCTAssertEqual(sureRequest("put Slack first", desk: desk), .place(["slack"], first: true))
    XCTAssertEqual(sureRequest("close this", desk: desk), .closeWindows(["slack"]))
    XCTAssertEqual(sureRequest("Move all the text editors next to each other", desk: desk), nil)
    XCTAssertEqual(sureRequest("put Photoshop before Slack", desk: desk), nil)
    XCTAssertEqual(matchClosed("photoshop", in: desk), "Adobe Photoshop 2026")

    // A new window or tab of an app that is open, which is not the same as showing it.
    for (text, piece, id) in [
        ("open a fresh safari browser", NewPiece.window, "budget"), ("open a new safari window", .window, "budget"), ("open another Safari", .window, "budget"),
        ("open a fresh safari tab", .tab, "budget"), ("Can you open a new tab in Safari, please", .tab, "budget"), ("new tab", .tab, "budget"),
        ("cmd+t in Safari", .tab, "budget"), ("open a new browser window", .window, "budget"), ("I need a blank tab", .tab, "budget"),
        ("new window", .window, "slack"), ("a new TextEdit window", .window, "notes"), ("open a private window", .privateWindow, "budget"),
        ("open a new terminal tab", .tab, "server"), ("open a new tab in the pull request window", .tab, "pull"),
    ] {
        guard case .new(piece, _, id, 1, nil)? = sureRequest(text, desk: desk) else { XCTAssertEqual(text, "a new \(piece.name)"); continue }
    }
    XCTAssertEqual(sureRequest("open three new tabs in Safari", desk: desk), .new(.tab, app: "Safari", beside: "budget", count: 3))
    XCTAssertEqual(sureRequest("open a new Safari window on screen 2", desk: desk), .new(.window, app: "Safari", beside: "budget", display: 2))
    XCTAssertEqual(sureRequest("open a new calendar window", desk: desk), .open(apps: ["Calendar"], display: nil))
    for text in [
        "open Safari", "show the new tab", "close the new tab", "put the new window first", "move Safari to a new window", "open a new terminal window", "give me two new terminals",
        "what is in the new window", "show me my browsers", "open a new tab with github.com", "clean this up", "clean up the windows", "clean my screen", "clean up", "open a window seat booking",
        "undo", "make Slack wider",
    ] {
        if case .new? = sureRequest(text, desk: desk) { XCTAssertEqual(text, "nothing new") }
    }
    // Pages, by address or by a well-known name.
    func opened(_ text: String) -> String {
        guard case .sites(let sites, let piece, let app, let id)? = sureRequest(text, desk: desk) else { return "nothing" }
        return "\(sites.map(\.url.absoluteString).joined(separator: " ")) \(piece.name) \(app ?? "-") \(id ?? "-")"
    }
    for (text, result) in [
        ("open github in a fresh safari tab", "https://github.com tab Safari budget"), ("open a new tab with github.com", "https://github.com tab Safari budget"),
        ("Open YouTube in a new window", "https://www.youtube.com window Safari budget"), ("open youtube", "https://www.youtube.com tab Safari budget"),
        ("go to bbc.com/news", "https://bbc.com/news tab Safari budget"), ("open a new safari tab for hacker news", "https://news.ycombinator.com tab Safari budget"),
        ("open github and youtube in new tabs", "https://github.com https://www.youtube.com tab Safari budget"), ("open example dot com in a new tab", "https://example.com tab Safari budget"),
        ("open localhost:3000 in a new tab", "http://localhost:3000 tab Safari budget"), ("open google docs in safari", "https://docs.google.com tab Safari budget"),
        ("can you open reddit in another tab please", "https://www.reddit.com tab Safari budget"), ("new tab github", "nothing"),
        // Windows and apps that are there, and other uses of the words.
        ("open slack", "nothing"), ("open the google sheets budget", "nothing"), ("open notes.txt", "nothing"), ("close github", "nothing"), ("put github next to slack", "nothing"),
        ("open a new tab", "nothing"), ("what is on youtube", "nothing"), ("open photoshop", "nothing"), ("show my github pull request", "nothing"), ("open mail me@example.com", "nothing"),
    ] where text != "new tab github" { XCTAssertEqual(text + " → " + opened(text), text + " → " + result) }
    XCTAssertEqual(opened("new tab github"), "https://github.com tab Safari budget")
    for text in ["open acme in a new tab", "open github in a private window"] {
        guard case .answer? = sureRequest(text, desk: desk) else { XCTAssertEqual(text, "an answer"); continue }
    }
    for text in ["open the pull request in a new window", "open Calendar in a new window", "open TextEdit in a new window"] {
        if case .answer? = sureRequest(text, desk: desk) { XCTAssertEqual(text, "no answer") }
    }
    func menu(_ items: [(String, String, Bool)]) -> [MenuCommand] { items.map { .init(title: $0.0, key: $0.1, plain: $0.2) } }
    let safari = menu([("Settings…", ",", true), ("New Window", "N", true), ("New Private Window", "N", false), ("New Tab", "T", true)])
    XCTAssertEqual([NewPiece.window, .tab, .privateWindow].map { newCommand($0, in: safari) }, [1, 3, 2])
    XCTAssertEqual(newCommand(.window, in: menu([("New Text File", "N", true), ("New Window", "N", false)])), 1)
    XCTAssertEqual(newCommand(.window, in: menu([("New", "N", true)])), 0)
    XCTAssertEqual(newCommand(.window, in: menu([("New Private Window", "N", false), ("New Finder Window", "N", true)])), 1)
    XCTAssertEqual(newCommand(.window, in: menu([("New Message", "N", true)])), nil)
    XCTAssertEqual(newCommand(.tab, in: menu([("Show Fonts", "T", true)])), nil)

    // The words correct the model where they are clear.
    func plan(_ action: String, _ text: String, _ more: [String: Any] = [:], on desk: AskDesk) -> (actions: [AskAction], problem: String?) {
        resolvePlan(["steps": [settle(action, text, desk: desk).merging(more) { a, _ in a }]], text: text, desk: desk)
    }
    XCTAssertEqual(plan("stack", "stack the terminals", on: desk).actions, [.gather(["server", "shell"], stacked: true)])
    XCTAssertEqual(plan("stack", "put the text editors next to each other", on: desk).actions, [.gather(["notes", "todo"], stacked: false)])
    XCTAssertEqual(plan("stack", "stack the text editors next to Slack", on: desk).actions.count, 1)
    XCTAssertEqual(plan("putBefore", "put the text editors next to each other", on: desk).actions, [.gather(["notes", "todo"], stacked: false)])
    XCTAssertEqual(plan("resize", "make the code as big as possible", on: desk).actions, [.sizes(["code"], .share(.full))])
    XCTAssertEqual(plan("putAfter", "send slack to the other screen", on: desk).actions, [.send(["slack"], display: 2)])
    XCTAssertEqual(plan("moveToScreen", "move all the windows on screen 2 to screen 1", on: desk).actions, [.send(["code", "server", "shell"], display: 1)])
    XCTAssertEqual(plan("hideApps", "hide everything except Slack", on: desk).actions, [.hide(apps: ["Safari", "TextEdit", "Visual Studio Code", "Terminal"])])
    XCTAssertEqual(plan("show", "how many browser windows are there", on: desk).actions.count, 1)
    let all = ["windows": desk.labels]
    XCTAssertEqual(plan("show", "open my browser", all, on: desk).actions, [.show("budget")])
    XCTAssertEqual(plan("show", "show my browsers", all, on: desk).actions, [.gather(["budget", "pull"], stacked: false)])
    // Closing has to be said, whatever the model chose.
    XCTAssertEqual(plan("closeWindows", "get the browsers off this screen", on: desk).actions, [.send(["budget", "pull"], display: 2)])
    XCTAssertEqual(plan("quitApps", "I can't see my terminals", on: desk).actions, [.hide(apps: ["Terminal"])])
    // Made-up windows, screens and steps do nothing.
    for step in [["action": "sideBySide", "windows": ["Nothing", "Else"]], ["action": "moveToScreen", "windows": ["Slack: general"], "screen": 7], ["action": "launchMissiles"], [:]] as [[String: Any]] {
        let (actions, problem) = resolvePlan(["steps": [step]], text: "", desk: desk)
        XCTAssertTrue(actions.isEmpty && problem != nil)
    }
    XCTAssertTrue(AskWords.answer("what is on screen 2?", ids: [], unknown: [], desk: desk).hasPrefix("3 windows are open on screen 2: Visual Studio Code and Terminal (2)"))
    XCTAssertTrue(AskWords.answer("is my calendar open?", ids: [], unknown: ["calendar"], desk: desk).hasPrefix("No"))
    XCTAssertEqual(askSteps("No, put it back"), ["put it back"])
    XCTAssertEqual(windowNames(["TextEdit", "TextEdit", "Slack"]), "2 TextEdit windows and Slack")

    // The layouts: nothing lost, nothing twice.
    func strip(_ columns: [[String]]) -> Workspace { Workspace(columns: columns.map { Column(width: 500, tiles: $0.map { Tile($0) }) }) }
    func shape(_ w: Workspace) -> [[String]] { w.columns.map { $0.tiles.map(\.id) } }
    var w = strip([["a"], ["b", "c"], ["d"], ["e"]])
    w.gather(["c", "e"], stacked: false, viewportWidth: 1840, gap: 16)
    XCTAssertEqual(shape(w), [["a"], ["c"], ["e"], ["b"], ["d"]])
    XCTAssertEqual(w.columns[1].width, 912)
    w.gather(["a", "b", "c", "d"], stacked: true, viewportWidth: 1840, gap: 16)
    XCTAssertEqual(shape(w), [["a", "b", "c"], ["d"], ["e"]])
    var messy = strip([["s1"], ["t1", "m1"], ["s2"], ["t2"], ["m2", "m3"]])
    messy.tidy(app: { String($0.prefix(1)) }, viewportWidth: 1840, gap: 16)
    XCTAssertEqual(shape(messy), [["s1"], ["s2"], ["t1"], ["t2"], ["m1"], ["m2", "m3"]])
    XCTAssertTrue(messy.columns.allSatisfy { $0.width == 912 })
    let once = messy
    messy.tidy(app: { String($0.prefix(1)) }, viewportWidth: 1840, gap: 16)
    XCTAssertTrue(messy.matchesIgnoringOffset(once))
    print("PASS: requests are read from the windows that are open, plans are checked, and gathering and tidying lose no window")
}
