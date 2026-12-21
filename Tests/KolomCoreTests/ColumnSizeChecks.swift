import CoreGraphics
import Foundation
import KolomCore

/// Sizes that fill a screen together, and where a new window opens.
func columnSizeChecks() throws {
    do {
        for viewport in [1360.0, 1840, 3376] {
            func w(_ share: ColumnShare) -> Double { share.width(viewport: viewport) }
            XCTAssertTrue(abs(w(.half) * 2 + 16 - viewport) < 0.01)
            XCTAssertTrue(abs(w(.third) + w(.twoThirds) + 16 - viewport) < 0.01)
            XCTAssertTrue(abs(w(.quarter) + w(.threeQuarters) + 16 - viewport) < 0.01)
            XCTAssertEqual(w(.full), viewport)
        }
        XCTAssertEqual(ColumnShare.offered(viewport: 1360), [.third, .half, .twoThirds, .full])
        XCTAssertEqual(ColumnShare.offered(viewport: 3376), ColumnShare.allCases)
        XCTAssertEqual(ColumnShare.offered(viewport: 800), [.half, .twoThirds, .full])

        var w = Workspace(columns: [Column(width: 640, tiles: [Tile("a")]), Column(width: 500, tiles: [Tile("b")])], focus: "a")
        func step(_ id: String, _ resize: ColumnResize) -> Double? {
            w.resizeColumn(id, resize, viewportWidth: 1360) ? w.columns[w.columnIndex(id)!].width.rounded() : nil
        }
        // 640 is a new window's width: it is a stop, and stepping comes back to it.
        XCTAssertEqual(step("a", .wider), 672)
        XCTAssertEqual(step("a", .wider), 901)
        XCTAssertEqual(step("a", .wider), 1360)
        XCTAssertEqual(step("a", .wider), nil)
        XCTAssertEqual(step("a", .narrower), 901)
        XCTAssertEqual(step("a", .narrower), 672)
        XCTAssertEqual(step("a", .narrower), 640)
        XCTAssertEqual(step("a", .narrower), 443)
        XCTAssertEqual(step("a", .narrower), nil)
        // A width set by hand replaces it, and survives a move along the strip.
        w.setWidth("a", 1000)
        XCTAssertEqual(step("a", .share(.full)), 1360)
        XCTAssertTrue(w.move("a", to: "b", placement: .after))
        XCTAssertEqual(step("a", .narrower), 1000)
        XCTAssertEqual(step("a", .share(.half)), 672)
        XCTAssertEqual(step("a", .share(.half)), nil)
        XCTAssertEqual(w.columns[0].width, 500)
        // A grid's columns stay equal; layouts saved before this still load.
        XCTAssertTrue(w.appendGrid(["g1", "g2"], columns: 2, rows: 1, name: "g", viewport: CGSize(width: 1360, height: 800)) != nil)
        XCTAssertEqual(step("g1", .narrower), 443)
        XCTAssertEqual(w.columns[2].width, w.columns[3].width)
        let old = #"{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","width":500,"tiles":[{"id":"x","weight":1}]}"#
        XCTAssertEqual(try JSONDecoder().decode(Column.self, from: Data(old.utf8)).ownWidth, nil)
        print("PASS: column sizes fill the screen together, and stepping returns to the width set by hand")
    }
    do {
        func strip(focus: String, offset: Double) -> Workspace {
            var w = Workspace(columns: ["a", "b", "c", "d"].map { Column(width: 600, tiles: [Tile($0)]) }, focus: focus)
            w.offset = offset
            return w
        }
        func open(_ w: Workspace, _ new: [String] = ["n"]) -> [String] {
            var w = w
            w.reconcile(w.windowIDs + new, defaultWidth: 600, viewportWidth: 1300)
            return w.windowIDs
        }
        XCTAssertEqual(open(strip(focus: "a", offset: 0)), ["a", "n", "b", "c", "d"])
        XCTAssertEqual(open(strip(focus: "a", offset: 0), ["n", "m"]), ["a", "n", "m", "b", "c", "d"])
        // Swiped away from "a" to "c" and "d": beside what is in view.
        XCTAssertEqual(open(strip(focus: "a", offset: 1100)), ["a", "b", "c", "n", "d"])
        // At the desktop, at the end.
        XCTAssertEqual(open(strip(focus: "a", offset: 2500)), ["a", "b", "c", "d", "n"])
        XCTAssertEqual(open(Workspace()), ["n"])
        // The window in use closed in the same pass.
        var closing = strip(focus: "a", offset: 0)
        closing.reconcile(["b", "c", "d", "n"], defaultWidth: 600, viewportWidth: 1300)
        XCTAssertTrue(closing.windowIDs.contains("n"))
        XCTAssertEqual(closing.windowIDs.count, 4)
        // Startup and forced passes keep adding at the end.
        var forced = strip(focus: "a", offset: 0)
        forced.reconcile(["a", "b", "c", "d", "n"], defaultWidth: 600)
        XCTAssertEqual(forced.windowIDs.last, "n")
        // Beside a grid, never inside it.
        var grid = Workspace()
        _ = grid.appendGrid(["1", "2", "3"], columns: 3, rows: 1, name: "g", viewport: CGSize(width: 1300, height: 800))
        grid.columns.append(Column(tiles: [Tile("z")]))
        XCTAssertEqual(open(grid), ["1", "2", "3", "n", "z"])
        print("PASS: a new window opens beside the column in use or in view, and never splits a grid")
    }
    XCTAssertEqual(resolveAsk(["action": "resizeColumn", "size": "Half"], displays: 1, pointerDisplay: 1), .run(.resize(.share(.half))))
    XCTAssertEqual(resolveAsk(["action": "resizeColumn", "size": "Wider"], displays: 1, pointerDisplay: 1), .run(.resize(.wider)))
    // A share written in the request wins over the model's reading of it.
    for (text, share) in [
        ("a third of the screen", ColumnShare.third), ("two thirds", .twoThirds), ("make it 3/4 wide", .threeQuarters), ("½", .half),
    ] {
        XCTAssertEqual(
            resolveAsk(["action": "resizeColumn", "size": "Quarter"], text: text, displays: 1, pointerDisplay: 1),
            .run(.resize(.share(share))))
    }
    XCTAssertEqual(writtenShare("make this wider"), nil)
    if case .run = resolveAsk(["action": "resizeColumn"], displays: 1, pointerDisplay: 1) { XCTAssertTrue(false) }
}
