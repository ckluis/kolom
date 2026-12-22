import CoreGraphics
import Foundation
import KolomCore

func shortcutChecks() throws {
    do {
        var keys = Shortcuts()
        XCTAssertEqual(keys.text(.wider), "⌃⌥→")
        XCTAssertEqual(keys.text(.focusWindow), "⌥1 … 9")
        XCTAssertEqual(keys.text(window: 3), "⌥3")
        XCTAssertEqual(keys.text(window: 10), "")
        // The standard keys never clash with each other.
        let all = keys.bindings
        XCTAssertEqual(all.count, ShortcutCommand.allCases.count + 8)
        XCTAssertEqual(Set(all.map { "\($0.combo.key)-\($0.combo.modifiers.rawValue)" }).count, all.count)
        for command in ShortcutCommand.allCases {
            XCTAssertEqual(keys.holder(of: command.standard), command)
            var copy = keys
            XCTAssertEqual(copy.set(command, to: command.standard), nil)
            XCTAssertTrue(copy.isAllStandard)
        }

        // Refused, with a reason, and nothing changes.
        let before = keys
        XCTAssertTrue(keys.set(.ask, to: KeyCombo(2, "D", [.option]))?.contains("the desktop") == true)
        XCTAssertTrue(keys.set(.ask, to: KeyCombo(21, "4", [.option]))?.contains("by number") == true)
        XCTAssertTrue(keys.set(.ask, to: KeyCombo(8, "C", [.command])) != nil)
        XCTAssertTrue(keys.set(.ask, to: KeyCombo(8, "C", [.shift])) != nil)
        XCTAssertTrue(keys.set(.focusWindow, to: KeyCombo(8, "C", [.control])) != nil)
        XCTAssertEqual(keys, before)

        // Taken, switched off, and the freed key given to another.
        XCTAssertEqual(keys.set(.ask, to: KeyCombo(49, "Space", [.control, .option])), nil)
        XCTAssertEqual(keys.text(.ask), "⌃⌥Space")
        XCTAssertEqual(keys.set(.desktop, to: KeyCombo(40, "K", [.option])), nil)
        XCTAssertTrue(keys.reset(.ask) != nil)
        keys.turnOff(.desktop)
        XCTAssertEqual(keys.text(.desktop), "")
        XCTAssertEqual(keys.reset(.ask), nil)
        XCTAssertFalse(keys.bindings.contains { $0.command == .desktop })
        XCTAssertEqual(keys.set(.commands, to: KeyCombo(122, "F1", [])), nil)
        XCTAssertEqual(keys.set(.focusWindow, to: KeyCombo(23, "5", [.control])), nil)
        XCTAssertEqual(keys.text(window: 5), "⌃5")
        XCTAssertEqual(keys.set(.ask, to: KeyCombo(21, "4", [.option])), nil)

        let saved = try JSONEncoder().encode(keys)
        XCTAssertEqual(try JSONDecoder().decode(Shortcuts.self, from: saved), keys)
        keys.resetAll()
        XCTAssertEqual(keys, Shortcuts())
        print("PASS: shortcuts can be changed or switched off, and never clash with each other")
    }
    do {
        func strip(_ columns: [[String]]) -> Workspace {
            Workspace(columns: columns.map { Column(width: 500, tiles: $0.map { Tile($0) }) })
        }
        func shape(_ w: Workspace) -> [[String]] { w.columns.map { $0.tiles.map(\.id) } }
        func carried(_ columns: [[String]], _ id: String, _ steps: CarryDirection...) -> [[String]]? {
            var w = strip(columns)
            for step in steps where !w.carry(id, step) { return nil }
            XCTAssertEqual(w.focus, id)
            return shape(w)
        }
        let abc = [["a"], ["b"], ["c"]]
        XCTAssertEqual(carried(abc, "b", .left), [["b"], ["a"], ["c"]])
        XCTAssertEqual(carried(abc, "b", .right), [["a"], ["c"], ["b"]])
        XCTAssertEqual(carried(abc, "a", .left), nil)
        XCTAssertEqual(carried(abc, "c", .right), nil)
        XCTAssertEqual(carried(abc, "b", .down), [["a", "b"], ["c"]])
        XCTAssertEqual(carried(abc, "b", .up), [["b", "a"], ["c"]])
        XCTAssertEqual(carried(abc, "a", .down), [["b", "a"], ["c"]])
        // In and out again on either side; up and down inside; not past its ends.
        XCTAssertEqual(carried(abc, "b", .down, .right), abc)
        XCTAssertEqual(carried(abc, "b", .down, .left), [["b"], ["a"], ["c"]])
        XCTAssertEqual(carried(abc, "b", .down, .up), [["b", "a"], ["c"]])
        XCTAssertEqual(carried([["a", "b"]], "a", .up), nil)
        XCTAssertEqual(carried([["a"]], "a", .down), nil)
        // A full column is passed over for the other side.
        XCTAssertEqual(carried([["a", "b", "c"], ["d"], ["e"]], "d", .down), [["a", "b", "c"], ["e", "d"]])
        XCTAssertEqual(carried([["a", "b", "c"], ["d"]], "d", .down), nil)

        // A column keeps its width as it moves.
        var wide = strip(abc)
        wide.setWidth("b", 900)
        XCTAssertTrue(wide.carry("b", .left))
        XCTAssertEqual(wide.columns[0].width, 900)
        XCTAssertEqual(wide.columns[0].ownWidth, 900)

        var grid = strip([["x"]])
        _ = grid.appendGrid(["1", "2", "3", "4"], columns: 2, rows: 2, name: "g", viewport: CGSize(width: 1300, height: 800))
        let filled = shape(grid)
        XCTAssertEqual(filled.count, 3)
        // Within a grid windows trade places, and it stays one grid of the same shape.
        let corner = filled[1][0]
        XCTAssertTrue(grid.carry(corner, .right))
        XCTAssertEqual(shape(grid)[2][0], corner)
        XCTAssertEqual(shape(grid)[1][0], filled[2][0])
        XCTAssertTrue(grid.carry(corner, .down))
        XCTAssertEqual(shape(grid)[2][1], corner)
        XCTAssertEqual(grid.columns.map(\.tiles.count), [1, 2, 2])
        XCTAssertEqual(grid.columns[1].gridID, grid.columns[2].gridID)
        // At its edge the window leaves; a column passes a grid whole.
        XCTAssertTrue(grid.carry(corner, .right))
        XCTAssertEqual(shape(grid).last!, [corner])
        XCTAssertTrue(grid.columns.last!.gridID == nil)
        XCTAssertTrue(grid.carry("x", .right))
        XCTAssertEqual(shape(grid)[2], ["x"])
        XCTAssertEqual(Set(grid.windowIDs), ["x", "1", "2", "3", "4"])
        print("PASS: a window moves along the strip, into and out of stacks, and a grid keeps its shape")
    }
}
