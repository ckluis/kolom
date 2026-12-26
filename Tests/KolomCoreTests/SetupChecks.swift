import Foundation
import KolomCore

private func strip(_ columns: [[String]], width: Double = 400) -> Workspace {
    Workspace(columns: columns.map { Column(width: width, tiles: $0.map { Tile($0) }) }, focus: columns.first?.first)
}

func setupChecks() throws {
    do {
        // Undo and redo, with windows that came and went in between.
        var history = LayoutHistory()
        let start = ["A": strip([["a"], ["b", "c"], ["d"]]), "B": strip([["x"]])]
        let spaces: [String: UInt64] = ["A": 1, "B": 2]
        var now = start
        _ = now["A"]!.bringToFront(["d"])
        history.record("moving d", before: start, after: now, spaces: spaces, at: 1)
        // Scrolling and focus alone are no change.
        var scrolled = now
        scrolled["A"]!.offset = 300
        scrolled["A"]!.focus = "c"
        history.record("nothing", before: now, after: scrolled, spaces: spaces, at: 2)
        now["A"]!.columns.insert(Column(width: 500, tiles: [Tile("new")]), at: 2)  // after a
        _ = now["A"]!.remove("c")
        guard case .done(let name, let back) = history.undo(now, spaces: spaces, at: 3) else { return XCTAssertTrue(false) }
        XCTAssertEqual(name, "moving d")
        XCTAssertEqual(back["A"]!.windowIDs, ["a", "new", "b", "d"])
        XCTAssertEqual(back["A"]!.columns[1].width, 500)
        XCTAssertEqual(back["B"], now["B"])
        guard case .done(_, let again) = history.redo(back, spaces: spaces, at: 4) else { return XCTAssertTrue(false) }
        XCTAssertEqual(again["A"]!.windowIDs, now["A"]!.windowIDs)
        guard case .done = history.undo(again, spaces: spaces, at: 5) else { return XCTAssertTrue(false) }
        guard case .nothing = history.undo(back, spaces: spaces, at: 6) else { return XCTAssertTrue(false) }
        // A new change ends redo.
        history.record("moving a", before: back, after: again, spaces: spaces, at: 7)
        guard case .nothing = history.redo(again, spaces: spaces, at: 8) else { return XCTAssertTrue(false) }
        // Another desktop is shown there now: nothing moves, and it can still be undone later.
        guard case .elsewhere = history.undo(again, spaces: ["A": 9, "B": 2], at: 9) else { return XCTAssertTrue(false) }
        guard case .done = history.undo(again, spaces: spaces, at: 9) else { return XCTAssertTrue(false) }
    }
    do {
        // Across displays, several steps in one, slider steps in one, and what cannot be undone.
        var history = LayoutHistory()
        let start = ["A": strip([["a"], ["b"]]), "B": strip([["x"]])]
        var moved = start
        _ = moved["A"]!.remove("b")
        moved["B"]!.columns.append(Column(width: 400, tiles: [Tile("b")]))
        var both = moved
        _ = both["B"]!.trade("x", "b")
        history.beginGroup()
        history.record("moving b", before: start, after: moved, spaces: [:], at: 1)
        history.record("swapping", before: moved, after: both, spaces: [:], at: 2)
        history.endGroup()
        guard case .done(_, let back) = history.undo(both, spaces: [:], at: 3) else { return XCTAssertTrue(false) }
        XCTAssertTrue(back.allSatisfy { $0.value.sameLayout(as: start[$0.key]!) })
        XCTAssertTrue(history.isEmpty)
        var width = start
        for step in 1...5 {
            var next = width
            next["A"]!.setWidth("a", 400 + Double(step) * 20)
            history.record("resizing a", before: width, after: next, spaces: [:], at: Double(step) * 0.1, continuous: true)
            width = next
        }
        guard case .done(_, let narrow) = history.undo(width, spaces: [:], at: 2) else { return XCTAssertTrue(false) }
        XCTAssertEqual(narrow["A"]!.columns[0].width, 400)
        history.record("moving b", before: start, after: moved, spaces: [:], at: 5)
        history.noteFixed("Slack has quit.")
        guard case .fixed("Slack has quit.") = history.undo(moved, spaces: [:], at: 6) else { return XCTAssertTrue(false) }
        history.noteGrid()
        guard case .grid = history.undo(moved, spaces: [:], at: 6) else { return XCTAssertTrue(false) }
        history.noteGrid()
        history.forgetGrid()
        guard case .done = history.undo(moved, spaces: [:], at: 6) else { return XCTAssertTrue(false) }
    }
    do {
        // Whatever is asked for, every window stays, exactly once, and column ids stay unique.
        var random = SystemRandomNumberGenerator()
        for _ in 0..<300 {
            func shuffled(_ ids: [String]) -> [String: Workspace] {
                var spaces = ["A": Workspace(), "B": Workspace()]
                for id in ids.shuffled(using: &random) {
                    let display = Bool.random(using: &random) ? "A" : "B"
                    if let last = spaces[display]!.columns.indices.last, Bool.random(using: &random) {
                        spaces[display]!.columns[last].tiles.append(Tile(id))
                    } else {
                        spaces[display]!.columns.append(Column(tiles: [Tile(id)]))
                    }
                }
                return spaces
            }
            let ids = (0..<9).map { "w\($0)" }
            let before = shuffled(Array(ids.prefix(7)))
            var now = before
            _ = now["A"]!.remove("w1"); _ = now["B"]!.remove("w1")
            for id in ["w7", "w8"] { now["A"]!.columns.insert(Column(tiles: [Tile(id)]), at: 0) }
            if let c = now["B"]!.columns.indices.first { now["B"]!.columns[c].tiles.append(Tile("w1")) } else { now["B"]!.columns = [Column(tiles: [Tile("w1")])] }
            for last in [false, true] {
                let result = rearranged(Bool.random(using: &random) ? before : ["A": before["A"]!], in: now, othersLast: last)
                XCTAssertEqual(result.values.flatMap(\.windowIDs).sorted(), now.values.flatMap(\.windowIDs).sorted())
                let columns = result.values.flatMap { $0.columns.map(\.id) }
                XCTAssertEqual(Set(columns).count, columns.count)
                XCTAssertTrue(result.values.allSatisfy { space in space.columns.allSatisfy { !$0.tiles.isEmpty } && (space.focus.map { space.columnIndex($0) != nil } ?? true) })
            }
        }
    }
    do {
        func live(_ id: String, _ app: String, _ title: String = "") -> SavedSetup.Live { .init(id: id, bundleID: "com.\(app)", app: app, title: title) }
        let open = [live("1", "Notes", "Draft"), live("2", "Safari", "Research"), live("3", "Safari", "Mail"), live("4", "Slack")]
        var a = strip([["1"], ["2", "4"]])
        let half = ColumnShare.half.width(viewport: 1600, gap: 16)
        a.columns[0].width = half
        let setup = SavedSetup(
            name: "Writing", workspaces: ["A": a, "B": strip([["3"]])], displays: [("A", 1600), ("B", 1000)],
            windows: Dictionary(uniqueKeysWithValues: open.map { ($0.id, $0) }), gap: 16)
        XCTAssertEqual(setup.apps.map(\.name), ["Notes", "Safari", "Slack"])
        XCTAssertEqual(setup.count(of: "com.Safari"), 2)
        XCTAssertEqual(try JSONDecoder().decode(SavedSetup.self, from: JSONEncoder().encode(setup)), setup)
        // The same windows, at other gaps: halves stay halves.
        let (same, none) = setup.arrangement(live: open.reversed(), displays: [("A", 1600), ("B", 1000)], gap: 24)
        XCTAssertTrue(none.isEmpty)
        XCTAssertEqual(same["A"]!.columns.map { $0.tiles.map(\.id) }, [["1"], ["2", "4"]])
        XCTAssertEqual(same["B"]!.windowIDs, ["3"])
        XCTAssertTrue(abs(same["A"]!.columns[0].width - ColumnShare.half.width(viewport: 1600, gap: 24)) < 0.01)
        // After a restart: by title, then by app; one Safari window is missing, and so is a display.
        let later = [live("9", "Slack"), live("8", "Safari", "Mail"), live("7", "Notes", "Other")]
        let (one, missing) = setup.arrangement(live: later, displays: [("C", 1000)], gap: 16)
        XCTAssertEqual(one["C"]!.windowIDs, ["7", "9", "8"])
        XCTAssertEqual(missing.map(\.title), ["Research"])
        // An app of another kind with the same window number is not that window.
        XCTAssertEqual(setup.arrangement(live: [live("1", "Mail")], displays: [("A", 1600)]).missing.count, 4)
        XCTAssertEqual(setup.targets(["A", "Z"]), ["A": "A", "B": "Z"])
        // Windows it does not know come after its own.
        let current = ["A": strip([["other"], ["2"], ["4"], ["1"], ["3"]])]
        let placed = rearranged(setup.arrangement(live: open, displays: [("A", 1600)]).strips, in: current, othersLast: true)
        XCTAssertEqual(placed["A"]!.windowIDs, ["1", "2", "4", "3", "other"])
        XCTAssertEqual(matchSetup("writing", in: ["Email", "Writing"]), "Writing")
        XCTAssertEqual(matchSetup("Gaming", in: ["Email", "Writing"]), nil)
        XCTAssertEqual(setupName("  “deep   work.” "), "Deep work")
    }
    do {
        for (said, action) in [
            ("undo", .undo), ("Undo that.", .undo), ("undo the last change", .undo), ("put it back", .undo), ("redo", .redo),
            ("put everything back the way it was", .undo),
            ("save this as writing", .save(name: "Writing")), ("Save this layout as Deep Work", .save(name: "Deep Work")),
            ("save my windows as the email setup", .save(name: "Email")), ("save this setup", .save(name: "")),
            ("remember this as Taxes please", .save(name: "Taxes")),
            ("set up Writing", .setUp(name: "Writing")), ("Setup writing", .setUp(name: "Writing")),
            ("switch to my Writing setup", .setUp(name: "Writing")), ("open the deep work layout", .setUp(name: "Deep work")),
            ("what setups do I have?", .setups), ("list my setups", .setups), ("delete the Writing setup", .forget(name: "Writing")),
            ("show the Kolom pull request", .focus(app: "Kolom pull request")), ("find my budget", .focus(app: "my budget")),
            ("go to Slack", .focus(app: "Slack")),
            ("why is my Mac so slow?", .check(.slow)), ("Which app is using the most memory?", .check(.memory)),
            ("what's eating my RAM", .check(.memory)), ("what is using the processor", .check(.processor)),
        ] as [(String, AskAction)] { XCTAssertEqual(writtenRequest(said), action) }
        for said in [
            "undo that grid", "set up 3x2 terminals", "set up six terminals", "show the desktop", "show performance", "go to the next column",
            "show Kolom's guide", "focus Safari and Notes", "make this wider", "go back", "show everything", "open Memory",
        ] { XCTAssertEqual(writtenRequest(said), nil) }
        XCTAssertEqual(resolveAsk(["action": "undoGrid"], text: "undo the thing", displays: 1, pointerDisplay: 1), .run(.undo))
        XCTAssertEqual(resolveAsk(["action": "undoGrid"], text: "undo that grid", displays: 1, pointerDisplay: 1), .run(.undoGrid))
        XCTAssertEqual(askSteps("Set up Writing and undo that"), ["Set up Writing", "undo that"])
        XCTAssertTrue(alwaysNeedsYes(.save(name: "Writing")) == nil)
        XCTAssertTrue(alwaysNeedsYes(.save(name: "Writing", replacing: true)) != nil && spokenNeedsYes(.forget(name: "Writing")) != nil)
    }
    do {
        let windows = [
            (id: "pr", app: "Safari", title: "Keep every desktop's strip by ckluis · Pull Request #42 · ckluis/kolom"),
            (id: "kolom", app: "Safari", title: "Kolom"), (id: "b1", app: "Numbers", title: "Budget 2026"),
            (id: "b2", app: "Safari", title: "Budget airlines"), (id: "t", app: "cmux", title: "~/projects/kolom"),
        ]
        for (said, ids) in [
            ("Kolom pull request", ["pr"]), ("the Numbers budget", ["b1"]), ("budget", ["b1", "b2"]), ("kolom", ["kolom"]),
            ("the Safari window about airlines", ["b2"]), ("invoice", []), ("the window", []), ("Safari", []), ("", []),
        ] { XCTAssertEqual(matchTitles(said, in: windows), ids) }
        XCTAssertEqual(shortTitle("a\n b", limit: 10), "a b")
        XCTAssertEqual(shortTitle(String(repeating: "x", count: 60)).count, 48)
    }
    do {
        let gigabyte = 1_073_741_824.0
        let apps = [
            MacReading.App(name: "cmux", memory: 18 * gigabyte, processor: 0.05, canQuit: true, sessions: 12),
            MacReading.App(name: "Safari", memory: 6.2 * gigabyte, processor: 0.1, canQuit: true),
            MacReading.App(name: "macOS", memory: 8 * gigabyte, processor: 0.7, canQuit: false),
        ]
        func ask(_ q: MacQuestion, memory: Double, processor: Double, pressure: Bool = false, stopped: [String] = []) -> (text: String, quit: String?) {
            macAnswer(q, MacReading(memory: memory, processor: processor, pressure: pressure, swap: 14 * gigabyte, stopped: stopped, apps: apps))
        }
        let short = ask(.slow, memory: 0.95, processor: 0.2, stopped: ["Preview"])
        XCTAssertEqual(short.quit, "Safari")
        XCTAssertEqual(
            short.text,
            "Memory is short: 95% is in use, with 14.0 GB moved to the disk. Preview has stopped answering; the card in its place can resume it. cmux uses the most: 18.0 GB. Quitting it would end 12 terminal sessions, so close what you can spare there. The biggest you could quit is Safari: 6.2 GB.")
        XCTAssertEqual(ask(.slow, memory: 0.5, processor: 0.95).quit, "Safari")
        XCTAssertTrue(ask(.slow, memory: 0.5, processor: 0.95).text.contains("macOS uses the most: 70%"))
        XCTAssertTrue(ask(.slow, memory: 0.5, processor: 0.1).quit == nil)
        XCTAssertEqual(ask(.memory, memory: 0.5, processor: 0.1).quit, "Safari")
        XCTAssertTrue(macAnswer(.memory, MacReading(memory: 0.4, processor: 0, pressure: false, swap: 0, stopped: [], apps: [])).quit == nil)
    }
    do {
        func link(_ text: String) -> KolomLink? { URL(string: text).flatMap(KolomLink.init) }
        XCTAssertEqual(link(KolomLink.setup("Deep work / ü")), .setUp("Deep work / ü"))
        XCTAssertEqual(link("KOLOM://undo"), .undo)
        XCTAssertEqual(link("kolom://ask?text=quit%20Safari%0Anow"), .ask("quit Safari now"))
        for text in ["kolom://setup/", "kolom://quit/Safari", "https://setup/Writing", "kolom://pause"] { XCTAssertTrue(link(text) == nil) }
    }
    print("PASS: layout changes undo and redo, saved setups place every window once, and titles, links and Mac questions are read")
}
