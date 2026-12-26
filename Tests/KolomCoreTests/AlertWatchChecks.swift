import CoreGraphics
import Foundation
import KolomCore

/// Which windows count as an alert hidden behind others.
func alertWatchChecks() throws {
    func window(_ number: UInt32, _ pid: Int32, _ x: Double, _ width: Double, height: Double = 1018) -> ShownWindow {
        ShownWindow(number: number, pid: pid, frame: CGRect(x: x, y: 46, width: width, height: height))
    }
    let claude = window(1, 10, 64, 1738)
    let notes = window(2, 20, 1818, 640)
    let alert = window(3, 30, 750, 420, height: 172)
    func numbers(_ found: [ShownWindow]) -> [UInt32] { found.map(\.number) }

    // What is there at the first look is not new, hidden or not.
    var watch = AlertWatch()
    XCTAssertTrue(watch.hidden(in: [claude, alert, notes], managed: [1, 2], at: 0).isEmpty)
    XCTAssertTrue(watch.hidden(in: [claude, alert, notes], managed: [1, 2], at: 1).isEmpty)

    // Opened directly behind the front window: found until it is dealt with.
    watch = AlertWatch()
    _ = watch.hidden(in: [claude, notes], managed: [1, 2], at: 0)
    XCTAssertEqual(numbers(watch.hidden(in: [claude, alert, notes], managed: [1, 2], at: 1)), [3])
    XCTAssertTrue(watch.isWaiting)
    XCTAssertEqual(numbers(watch.hidden(in: [claude, alert, notes], managed: [1, 2], at: 2)), [3])
    watch.settle(3)
    XCTAssertFalse(watch.isWaiting)
    // The user may put it behind again.
    XCTAssertTrue(watch.hidden(in: [claude, alert, notes], managed: [1, 2], at: 3).isEmpty)
    // One that closed and opened again is new.
    _ = watch.hidden(in: [claude, notes], managed: [1, 2], at: 4)
    XCTAssertEqual(numbers(watch.hidden(in: [claude, alert, notes], managed: [1, 2], at: 5)), [3])

    // In front, beside, or behind a window of its own app: nothing to do.
    for desk in [[alert, claude, notes], [notes, alert], [window(4, 30, 64, 1738), alert]] {
        watch = AlertWatch()
        _ = watch.hidden(in: desk.filter { $0.number != 3 }, managed: [1, 2], at: 0)
        XCTAssertTrue(watch.hidden(in: desk, managed: [1, 2], at: 1).isEmpty)
    }
    // Kolom's own columns open behind others too.
    watch = AlertWatch()
    _ = watch.hidden(in: [claude], managed: [1], at: 0)
    XCTAssertTrue(watch.hidden(in: [claude, alert], managed: [1, 3], at: 1).isEmpty)

    // An app that never says what it opened is not asked for ever; an alert waits longer
    // for a pause in typing, but not for ever either.
    watch = AlertWatch()
    _ = watch.hidden(in: [claude], managed: [1], at: 0)
    _ = watch.hidden(in: [claude, alert], managed: [1], at: 1)
    XCTAssertTrue(watch.hidden(in: [claude, alert], managed: [1], at: 6).isEmpty)
    XCTAssertFalse(watch.isWaiting)
    watch = AlertWatch()
    _ = watch.hidden(in: [claude], managed: [1], at: 0)
    _ = watch.hidden(in: [claude, alert], managed: [1], at: 1)
    watch.confirm(3)
    XCTAssertEqual(numbers(watch.hidden(in: [claude, alert], managed: [1], at: 40)), [3])
    XCTAssertTrue(watch.hidden(in: [claude, alert], managed: [1], at: 62).isEmpty)

    // Another Space brought these into view; they did not just open.
    watch = AlertWatch()
    _ = watch.hidden(in: [notes], managed: [2], at: 0)
    watch.reset()
    XCTAssertTrue(watch.hidden(in: [claude, alert], managed: [1], at: 1).isEmpty)
    print("PASS: alerts that open behind other apps are found once, and nothing else is")
}
