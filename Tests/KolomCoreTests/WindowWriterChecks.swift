import CoreGraphics
import Foundation
import KolomCore

/// A stand-in for apps: each target answers after its own delay, with a scripted outcome.
private final class FakeApps {
    typealias Writer = WindowWriter<String>
    private let lock = NSLock()
    private var sent: [(String, Writer.Step)] = []
    private var reports: [(String, CGRect, Writer.Failure?)] = []
    private var script: [String: [Writer.Outcome]] = [:]
    var delay: [String: Double] = [:]
    func plan(_ target: String, _ outcomes: [Writer.Outcome]) { script[target] = outcomes }
    func answer(_ target: String, _ step: Writer.Step) -> Writer.Outcome {
        Thread.sleep(forTimeInterval: delay[target] ?? 0)
        lock.lock()
        defer { lock.unlock() }
        sent.append((target, step))
        guard var next = script[target], !next.isEmpty else { return .done }
        let outcome = next.removeFirst()
        script[target] = next
        return outcome
    }
    func note(_ id: String, _ frame: CGRect, _ failure: Writer.Failure?) {
        lock.lock()
        reports.append((id, frame, failure))
        lock.unlock()
    }
    func steps(_ target: String) -> [Writer.Step] {
        lock.lock()
        defer { lock.unlock() }
        return sent.filter { $0.0 == target }.map(\.1)
    }
    func results(_ id: String) -> [Writer.Failure?] {
        lock.lock()
        defer { lock.unlock() }
        return reports.filter { $0.0 == id }.map(\.2)
    }
}

func windowWriterChecks() throws {
    let screens = [CGRect(x: 0, y: 0, width: 1600, height: 1000)]
    let start = CGRect(x: 100, y: 40, width: 600, height: 800)
    func at(_ x: Double, width: Double = 600) -> CGRect { CGRect(x: x, y: 40, width: width, height: 800) }
    func settle(_ seconds: Double = 2, until done: () -> Bool) {
        let end = Date().addingTimeInterval(seconds)
        while !done() && Date() < end { Thread.sleep(forTimeInterval: 0.005) }
    }
    let apps = FakeApps()
    let writer = WindowWriter<String>(
        delays: .init(staging: 0.03, correction: 0.05, firstRetry: 0.03, secondRetry: 0.03),
        send: { apps.answer($0, $1) }, report: { apps.note($0, $1, $2) })
    func move(_ id: String, app: Int32, _ frame: CGRect, resize: Bool = false, wait: Bool = false) {
        writer.move(id, app: app, target: id, from: start, to: frame, resize: resize, screens: screens, wait: wait)
    }

    // A slow app delays neither the caller nor another app, and gets only the newest frame.
    apps.delay["slow"] = 0.15
    let began = Date()
    for x in 1...40 {
        move("slow", app: 1, at(Double(x)))
        move("quick", app: 2, at(Double(x)))
    }
    XCTAssertTrue(Date().timeIntervalSince(began) < 0.1)
    XCTAssertTrue(writer.isOpen("slow"))
    settle { !writer.isOpen("quick") }
    XCTAssertTrue(Date().timeIntervalSince(began) < 0.14)
    XCTAssertEqual(apps.steps("quick").last, .position(CGPoint(x: 40, y: 40)))
    settle { !writer.isOpen("slow") }
    XCTAssertTrue(apps.steps("slow").count <= 2)
    XCTAssertEqual(apps.steps("slow").last, .position(CGPoint(x: 40, y: 40)))
    XCTAssertFalse(writer.isOpen("slow"))

    // A move that overtakes a resize still sends the size.
    apps.delay["both"] = 0.05
    move("both", app: 3, at(5))
    move("both", app: 3, at(100, width: 700), resize: true)
    move("both", app: 3, at(90, width: 700))
    settle { !writer.isOpen("both") }
    XCTAssertTrue(apps.steps("both").contains(.size(CGSize(width: 700, height: 800))))
    settle { apps.steps("both").last == .position(CGPoint(x: 90, y: 40)) }
    XCTAssertEqual(apps.steps("both").last, .position(CGPoint(x: 90, y: 40)))

    // Growing past the screen's edge: move, then size, then the final position.
    move("staged", app: 4, at(20, width: 1550), resize: true)
    settle { apps.steps("staged").count == 3 }
    XCTAssertEqual(
        apps.steps("staged"),
        [.position(CGPoint(x: 20, y: 40)), .size(CGSize(width: 1550, height: 800)), .position(CGPoint(x: 20, y: 40))])

    // Busy is tried again; a refusal and an app that never answers are reported once.
    apps.plan("busy", [.busy(-25204), .busy(-25204), .done])
    move("busy", app: 5, at(8))
    settle { !writer.isOpen("busy") }
    settle { apps.results("busy").count == 1 }
    XCTAssertEqual(apps.results("busy"), [nil])
    XCTAssertEqual(apps.steps("busy").count, 3)
    apps.plan("hung", [.busy(-25204), .busy(-25204), .busy(-25204)])
    move("hung", app: 6, at(8, width: 500), resize: true)
    settle { apps.results("hung").count == 1 }
    XCTAssertEqual(apps.results("hung"), [.resize(-25204)])
    apps.plan("fixed", [.refused(-25200)])
    move("fixed", app: 7, at(8))
    settle { apps.results("fixed").count == 1 }
    XCTAssertEqual(apps.results("fixed"), [.move(-25200)])

    // Restoring: what was waiting is dropped, and the restored frame goes last.
    apps.delay["restored"] = 0.05
    move("restored", app: 8, at(1))
    Thread.sleep(forTimeInterval: 0.01)
    move("restored", app: 8, at(2))
    writer.cancelAll()
    move("restored", app: 8, at(300), wait: true)
    XCTAssertEqual(apps.steps("restored"), [.position(CGPoint(x: 1, y: 40)), .position(CGPoint(x: 300, y: 40))])

    // Settling counts from when a slow app had the frame, not from when it was asked for.
    var feedback = GeometryFeedback()
    feedback.recordWrite("a", frame: at(8), time: 10)
    feedback.delivered("a", frame: at(8), time: 12)
    feedback.delivered("a", frame: at(9), time: 20)
    XCTAssertEqual(feedback.decision("a", actual: at(50), time: 12.3, userGesture: false), .settling)
    XCTAssertEqual(feedback.decision("a", actual: at(50), time: 12.7, userGesture: false), .retry)
    print("PASS: a slow app delays only its own windows, and every window ends at its newest frame and size")
}

/// Which strip changes the rails must redraw for.
func railRedrawChecks() throws {
    let strip = Workspace(columns: [
        Column(width: 600, tiles: [Tile("a")]), Column(width: 400, tiles: [Tile("b"), Tile("c")]),
    ], focus: "a")
    var scrolled = strip
    scrolled.offset = 240
    XCTAssertTrue(strip.matchesIgnoringOffset(scrolled))
    var resized = strip
    resized.setWidth("a", 700)
    resized.setHeight("b", height: 500, availableHeight: 900)
    XCTAssertFalse(strip.matchesIgnoringOffset(resized))
    XCTAssertTrue(strip.matchesIgnoringSizes(resized))
    var refocused = strip
    refocused.focus = "b"
    var reordered = strip
    XCTAssertTrue(reordered.move("c", to: "b", placement: .above))
    var unstacked = strip
    unstacked.extract("c")
    for other in [refocused, reordered, unstacked, Workspace()] {
        XCTAssertFalse(strip.matchesIgnoringOffset(other))
        XCTAssertFalse(strip.matchesIgnoringSizes(other))
    }
    print("PASS: the rails redraw for windows, order and focus, not for scrolling or a drag's steps")
}
