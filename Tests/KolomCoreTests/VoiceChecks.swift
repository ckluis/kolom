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
        XCTAssertTrue(spokenNeedsReturn(.pause) != nil)
        XCTAssertTrue(spokenNeedsReturn(.undoGrid) != nil)
        XCTAssertTrue(spokenNeedsReturn(.grid(columns: 10, rows: 6, display: 1)) != nil)
        XCTAssertTrue(spokenNeedsReturn(.grid(columns: 4, rows: 3, display: 1)) == nil)
        XCTAssertTrue(spokenNeedsReturn(.open(apps: ["Safari"], display: nil)) == nil)
    }
    print("PASS: apps are matched by how people say them; a pause ends a spoken request, and big ones wait for Return")
}
