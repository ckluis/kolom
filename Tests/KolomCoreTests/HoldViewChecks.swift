import KolomCore

func holdViewChecks() throws {
    func strip(_ ids: String...) -> Workspace {
        Workspace(columns: ids.map { Column(width: 500, tiles: [Tile($0)]) }, focus: ids.first)
    }
    let gap = 16.0, step = 500 + gap
    var before = strip("a", "b", "c", "d")
    before.offset = 2 * step + 40  // c is cut off at the left edge
    func after(_ ids: [String]) -> Workspace {
        var space = before
        space.reconcile(ids, defaultWidth: 500)
        space.holdView(from: before)
        return space
    }
    XCTAssertEqual(after(["a", "b", "c", "d"]).offset, before.offset)
    // One or both columns left of the view go: c stays where it is.
    XCTAssertEqual(after(["b", "c", "d"]).offset, step + 40)
    XCTAssertEqual(after(["c", "d"]).offset, 40)
    // To the right, nothing moves; the first one in view goes and d takes its place.
    XCTAssertEqual(after(["a", "b", "c"]).offset, before.offset)
    XCTAssertEqual(after(["a", "b", "d"]).offset, before.offset)
    XCTAssertEqual(after(["b", "d"]).offset, step + 40)
    XCTAssertEqual(after(["a"]).offset, step + 40)

    // Away and back again leaves the view as it was.
    let slot = before.slot(of: "a")!
    let without = after(["b", "c", "d"])
    var back = without
    back.reconcile(["b", "c", "d", "a"], defaultWidth: 500)
    XCTAssertTrue(back.restore("a", to: slot))
    back.holdView(from: without)
    XCTAssertEqual(back.windowIDs, ["a", "b", "c", "d"])
    XCTAssertEqual(back.offset, before.offset)

    // The view starts in the gap before "b", which then becomes the first column.
    before.offset = step - 1
    XCTAssertEqual(after(["b", "c", "d"]).offset, 0)

    // At the desktop past the end, it stays the desktop.
    before.offset = 4 * step
    XCTAssertEqual(after(["a", "c", "d"]).offset, 3 * step)
    XCTAssertEqual(after([]).offset, 0)
    var empty = Workspace()
    empty.reconcile(["a"], defaultWidth: 500)
    empty.holdView(from: Workspace())
    XCTAssertEqual(empty.offset, 0)

    // The window in use closes: its neighbour is in use.
    before.focus = "c"
    XCTAssertEqual(after(["a", "b", "d"]).focus, "d")
    XCTAssertEqual(after(["a", "b"]).focus, "b")
    XCTAssertEqual(after(["a", "b", "c"]).focus, "c")
    print("PASS: columns that come or go left of the view do not move what is in view")
}
