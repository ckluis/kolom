import CoreGraphics
import KolomCore

/// 2026-12-22: cmux, out of view on a small display, was pushed onto the next one as that
/// display came on, and was left there after two tries.
func astrayChecks() throws {
    let target = CGRect(x: -1834, y: 46, width: 1840, height: 1018)
    let pushed = CGRect(x: -1834, y: 1080, width: 1858, height: 1050)
    func tries(astray: Bool) -> Int {
        var feedback = GeometryFeedback()
        feedback.recordWrite("cmux", frame: target, time: 0)
        var writes = 1
        for tick in 1..<200 {
            let time = Double(tick) * 0.5
            if feedback.decision("cmux", actual: pushed, time: time, userGesture: false, astray: astray) == .retry {
                feedback.recordWrite("cmux", frame: target, time: time)
                writes += 1
            }
        }
        return writes
    }
    XCTAssertEqual(tries(astray: false), 2)
    XCTAssertEqual(tries(astray: true), 6)
    var feedback = GeometryFeedback()
    feedback.recordWrite("cmux", frame: target, time: 0)
    XCTAssertEqual(feedback.decision("cmux", actual: target, time: 9, userGesture: false, astray: false), .unchanged)
    // Kolom starts and for 40 s sees no window at all: the saved strip is not given up.
    var hold = StartupHold(["cmux", "safari", "closed"], until: 15)
    for now in stride(from: 0.0, through: 40, by: 1.5) {
        XCTAssertEqual(hold.held(discovered: [], now: now, isRunning: { _ in true }, isBusy: { _ in false }).count, 3)
    }
    XCTAssertEqual(
        hold.held(discovered: ["cmux"], now: 41, isRunning: { _ in true }, isBusy: { _ in false }), ["safari", "closed"])
    XCTAssertEqual(
        hold.held(discovered: ["cmux", "safari"], now: 47, isRunning: { _ in true }, isBusy: { _ in false }), [])
    XCTAssertEqual(hold.dropped, ["closed"])
    // A display that goes and comes back: each shows what it did.
    var memory = DisplayMemory()
    var small = Workspace(), large = Workspace()
    small.reconcile(["cmux", "safari", "claude"], defaultWidth: 1000)
    small.offset = 2032
    large.reconcile(["settings"], defaultWidth: 700)
    var strips = ["PM": small, "LG": large]
    let live: Set<String> = ["cmux", "safari", "claude", "settings"]
    memory.reconnect(workspaces: &strips, connected: ["LG"], primary: "LG", live: live)
    XCTAssertEqual(strips["LG"]!.windowIDs, ["settings", "cmux", "safari", "claude"])
    strips["LG"]!.offset = 1732
    memory.reconnect(workspaces: &strips, connected: ["PM", "LG"], primary: "PM", live: live)
    XCTAssertEqual(strips["PM"]!.windowIDs, ["cmux", "safari", "claude"])
    XCTAssertEqual(strips["PM"]!.offset, 2032)
    XCTAssertEqual(strips["LG"]!.windowIDs, ["settings"])
    XCTAssertEqual(strips["LG"]!.offset, 0)
    print("PASS: a window pushed onto another display is asked back several times, then left")
}
