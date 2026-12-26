import Foundation
import KolomCore

func voiceChecks() throws {
    do {
        func ask(_ fields: [String: Any], _ text: String = "") -> AskOutcome {
            resolveAsk(fields, text: text, displays: 2, pointerDisplay: 1)
        }
        XCTAssertEqual(
            ask(["action": "openApps", "apps": ["Safari", " Notes ", "safari"]]),
            .run(.open(apps: ["Safari", "Notes"], display: nil)))
        XCTAssertEqual(
            ask(["action": "openApps", "apps": ["Notes"], "display": 2]), .run(.open(apps: ["Notes"], display: 2)))
        XCTAssertEqual(ask(["action": "openApps", "app": "Notes"]), .run(.open(apps: ["Notes"], display: nil)))
        XCTAssertEqual(ask(["action": "openApps"]), .explain("Which app should I open?"))
        XCTAssertEqual(
            ask(["action": "openApps", "apps": (1...11).map { "App \($0)" }]), .explain("I can open at most 10 apps at once."))
        // A screen the model left out is read from the words; one that is not there is still refused.
        XCTAssertEqual(
            ask(["action": "openApps", "apps": ["Notes"]], "open Notes on screen two"), .run(.open(apps: ["Notes"], display: 2)))
        XCTAssertEqual(
            ask(["action": "openApps", "apps": ["Notes"]], "open Notes on monitor 5"),
            .explain("There is no screen 5; this Mac has 2."))
        XCTAssertEqual(writtenScreen("make this half the screen", displays: 2), nil)
        XCTAssertEqual(writtenScreen("open Notes on the left monitor", displays: 3), 1)
        XCTAssertEqual(writtenScreen("open Notes on my right-hand screen", displays: 3), 3)
        XCTAssertEqual(writtenScreen("open Notes on the left monitor", displays: 1), nil)
        // "Open" opens, even when the model answers with focus.
        XCTAssertEqual(
            ask(["action": "focusApp", "app": "Safari"], "Open Safari"), .run(.open(apps: ["Safari"], display: nil)))
        XCTAssertEqual(ask(["action": "focusApp", "app": "Safari"], "focus Safari"), .run(.focus(app: "Safari")))
    }
    do {
        let apps = [
            "Safari", "Notes", "Google Chrome", "Google Chrome Canary", "Visual Studio Code", "cmux", "zoom.us", "Terminal",
            "Activity Monitor", "Mail", "Calendar",
        ]
        for (said, app) in [
            ("safari", "Safari"), ("the Notes app", "Notes"), ("Chrome", "Google Chrome"), ("VS Code", "Visual Studio Code"),
            ("Commux", "cmux"), ("C mux", "cmux"), ("Zoom", "zoom.us"), ("Activity Monitor", "Activity Monitor"),
            ("chrome canary", "Google Chrome Canary"),
        ] { XCTAssertEqual(matchApp(said, in: apps), app) }
        for said in ["", "Photoshop", "…", "a", "Slack"] { XCTAssertEqual(matchApp(said, in: apps), nil) }
        // Two apps that sound the same are not guessed between.
        XCTAssertEqual(matchApp("Natos", in: ["Notes", "Nutus"]), nil)
    }
    do {
        let start = Date(timeIntervalSince1970: 0)
        func at(_ seconds: Double) -> Date { start.addingTimeInterval(seconds) }
        // Nothing said: the microphone closes.
        var turn = VoiceTurn(started: start)
        turn.heard("  ", at: at(5))
        XCTAssertEqual(turn.check(at: at(7.9)), .wait)
        XCTAssertEqual(turn.check(at: at(8)), .giveUp)
        // Words that keep coming keep it open; the same words again do not.
        turn = VoiceTurn(started: start)
        turn.heard("Open", at: at(6))
        turn.heard("Open Safari", at: at(7))
        turn.heard("Open Safari", at: at(8))
        // Neither does the full stop the transcriber adds later.
        turn.heard("Open Safari.", at: at(8.4))
        XCTAssertEqual(turn.words, "Open Safari")
        XCTAssertEqual(turn.check(at: at(8.5)), .wait)
        XCTAssertEqual(turn.check(at: at(8.7)), .submit)
        // A request that is clearly not finished gets longer.
        turn.heard("Open Safari and", at: at(8.5))
        XCTAssertEqual(turn.check(at: at(11)), .wait)
        XCTAssertEqual(turn.check(at: at(11.6)), .submit)
    }
    do {
        XCTAssertTrue(spokenNeedsYes(.pause) != nil)
        XCTAssertTrue(spokenNeedsYes(.undoGrid) != nil)
        XCTAssertTrue(spokenNeedsYes(.grid(columns: 10, rows: 6, display: 1)) != nil)
        XCTAssertTrue(spokenNeedsYes(.grid(columns: 4, rows: 3, display: 1)) == nil)
        XCTAssertTrue(spokenNeedsYes(.open(apps: ["Safari"], display: nil)) == nil)
    }
    do {
        // Rearranging and closing are read from the words.
        for (said, action) in [
            ("close Safari", .quit(apps: ["Safari"])), ("Quit Slack, Notes and Mail.", .quit(apps: ["Slack", "Notes", "Mail"])),
            ("close this window", .closeWindow()), ("close the Safari window", .closeWindow(app: "Safari")),
            ("hide Slack", .hide(apps: ["Slack"])),
            ("put Slack before Safari", .reorder(app: "Slack", .beside(app: "Safari", .before))),
            ("please move VS Code to the right of the Notes app", .reorder(app: "VS Code", .beside(app: "Notes", .after))),
            ("stack Notes under Safari", .reorder(app: "Notes", .beside(app: "Safari", .below))),
            ("move this to the front", .reorder(.first)), ("move the Safari window to the end", .reorder(app: "Safari", .last)),
            ("move this window left", .reorder(.step(.left))), ("swap Safari and Notes", .reorder(app: "Safari", .swap(app: "Notes"))),
            ("reorder them Slack, Safari, Notes", .order(apps: ["Slack", "Safari", "Notes"])),
            ("put my apps in this order Safari then Notes", .order(apps: ["Safari", "Notes"])),
            ("put Slack and Notes first", .order(apps: ["Slack", "Notes"])),
        ] as [(String, AskAction)] { XCTAssertEqual(writtenRequest(said), action) }
        for said in [
            "close everything", "close all apps", "close the terminals", "close my windows", "move Slack to screen 1",
            "move this to the left monitor", "open Safari", "reorder my windows", "",
        ] { XCTAssertEqual(writtenRequest(said), nil) }
        // The model may not add apps to close, nor turn a lost name into the window in use.
        for fields: [String: Any] in [
            ["action": "quitApps", "apps": ["Safari", "Mail"]], ["action": "quitApps", "apps": ["all apps"]],
            ["action": "closeWindow"], ["action": "closeWindow", "app": "Mail"],
        ] {
            guard case .explain = resolveAsk(fields, text: "shut everything down, all apps, Safari", displays: 1, pointerDisplay: 1)
            else { XCTAssertTrue(false); continue }
        }
        XCTAssertEqual(
            resolveAsk(["action": "resizeColumn", "size": "Narrower"], text: "make the Notes window narrower", displays: 1, pointerDisplay: 1),
            .run(.resize(.narrower, app: "Notes")))
        XCTAssertEqual(
            resolveAsk(["action": "resizeColumn", "size": "Wider"], text: "make this wider", displays: 1, pointerDisplay: 1),
            .run(.resize(.wider)))
        XCTAssertEqual(
            askSteps("Open Notes, then put it first and close Slack."), ["Open Notes", "put it first", "close Slack"])
        XCTAssertEqual(askSteps("open Safari and Notes"), ["open Safari and Notes"])
        XCTAssertEqual(askSteps("arrange Slack, then Safari and Notes"), ["arrange Slack, then Safari and Notes"])
        XCTAssertEqual(resolvePronoun("put it first", app: "Notes"), "put Notes first")
        XCTAssertEqual(askSubject(.open(apps: ["Notes"], display: nil)), "Notes")
        XCTAssertTrue(spokenNeedsYes(.quit(apps: ["Safari"])) == "quit Safari")
        XCTAssertTrue(spokenNeedsYes(.closeWindow(), window: "Mail") == "close this window (Mail)")
        XCTAssertTrue(spokenAnswer("Yes") == .yes && spokenAnswer("never mind") == .no)
        XCTAssertTrue(spokenAnswer("yes open Safari") == nil && spokenAnswer("") == nil)
    }
    do {
        func strip() -> Workspace {
            var space = Workspace()
            space.columns = [["a"], ["b", "c"], ["d"]].enumerated().map { i, ids in Column(width: 400 + Double(i) * 100, tiles: ids.map { Tile($0) }) }
            return space
        }
        var space = strip()
        XCTAssertTrue(space.trade("a", "d"))
        XCTAssertEqual(space.windowIDs, ["d", "b", "c", "a"])
        XCTAssertEqual(space.columns.map(\.width), [600, 500, 400])
        XCTAssertTrue(space.trade("a", "c"))
        XCTAssertEqual(space.windowIDs, ["d", "b", "a", "c"])
        XCTAssertFalse(space.trade("a", "a"))
        space = strip()
        XCTAssertTrue(space.bringToFront(["d", "c", "missing"]))
        XCTAssertEqual(space.windowIDs, ["d", "b", "c", "a"])
        XCTAssertFalse(space.bringToFront(["d", "b"]))
        space = strip()
        XCTAssertTrue(space.carryToEnd("c", first: true))
        XCTAssertEqual(space.windowIDs, ["c", "a", "b", "d"])
        XCTAssertTrue(space.carryToEnd("a", first: false))
        XCTAssertEqual(space.windowIDs, ["c", "b", "d", "a"])
        XCTAssertFalse(space.carryToEnd("a", first: false))
        XCTAssertEqual(space.columns.count, 4)
    }
    print("PASS: apps are matched by how people say them; a pause ends a spoken request, and big ones wait for Return")
}
