import CoreGraphics
import KolomCore

func drawnWatchChecks() {
    let place = CGRect(x: 1164, y: 46, width: 740, height: 1018)
    let edge = CGRect(x: 1914, y: 46, width: 740, height: 1018)
    func reading(_ reported: CGRect, _ drawn: CGRect) -> [DrawnWatch.Reading] { [.init(id: "s", reported: reported, drawn: drawn)] }

    // Reported in view, drawn past the edge (System Settings, 25 December 2026).
    var watch = DrawnWatch()
    XCTAssertTrue(watch.toNudge(reading(place, edge), at: 0).isEmpty)
    XCTAssertTrue(watch.isWaiting)
    XCTAssertTrue(watch.toNudge(reading(place, edge), at: 0.5).isEmpty)
    XCTAssertEqual(watch.toNudge(reading(place, edge), at: 1), ["s"])
    XCTAssertTrue(watch.stuck.isEmpty)
    // The nudge did not help: reported as stuck, and not nudged again.
    XCTAssertTrue(watch.toNudge(reading(place, edge), at: 2).isEmpty)
    XCTAssertEqual(watch.stuck, ["s"])
    XCTAssertFalse(watch.isWaiting)
    // Scrolled elsewhere, or out of view: still stuck.
    XCTAssertTrue(watch.toNudge(reading(place.offsetBy(dx: -500, dy: 0), edge), at: 3).isEmpty)
    XCTAssertTrue(watch.toNudge([], at: 4).isEmpty)
    XCTAssertEqual(watch.stuck, ["s"])
    // It follows again, or closed.
    var followed = watch
    XCTAssertTrue(followed.toNudge(reading(place, place), at: 5).isEmpty)
    XCTAssertTrue(followed.stuck.isEmpty)
    watch.retain([])
    XCTAssertTrue(watch.stuck.isEmpty)

    // Helped by the nudge.
    watch = DrawnWatch()
    _ = watch.toNudge(reading(place, edge), at: 0)
    XCTAssertEqual(watch.toNudge(reading(place, edge), at: 1), ["s"])
    XCTAssertTrue(watch.toNudge(reading(place, place), at: 2).isEmpty)
    XCTAssertFalse(watch.isWaiting)
    XCTAssertTrue(watch.stuck.isEmpty)

    // Read in the middle of a move, or rounded: nothing to do.
    watch = DrawnWatch()
    _ = watch.toNudge(reading(place, edge), at: 0)
    XCTAssertTrue(watch.toNudge(reading(place, place.offsetBy(dx: 40, dy: 0)), at: 1).isEmpty)
    XCTAssertTrue(watch.toNudge(reading(place, place.offsetBy(dx: 1, dy: 0)), at: 2).isEmpty)
    XCTAssertFalse(watch.isWaiting)

    // Parked past the right edge but drawn over the left of the screen (Terminal, 28 December 2026).
    let view = CGRect(x: 64, y: 46, width: 1840, height: 1018)
    let stranded = CGRect(x: 0, y: 0, width: 643, height: 1024)
    let card = strandedCardFrame(stranded, above: [CGRect(x: 793, y: 46, width: 1518, height: 1018)], viewport: view)
    XCTAssertTrue(card.map { stranded.contains($0) && view.contains($0) } ?? false)
    // Another window is in front of it there.
    XCTAssertTrue(strandedCardFrame(stranded, above: [CGRect(x: 137, y: 46, width: 640, height: 1018)], viewport: view) == nil)
    print("PASS: a window drawn away from where its app reports it is found, nudged once, then reported as stuck")
}
