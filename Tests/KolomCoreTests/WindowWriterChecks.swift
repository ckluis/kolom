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
    /// What each window reports, one reading after another; the last one stays.
    private var readings: [String: [CGRect]] = [:]
    func show(_ target: String, _ frames: [CGRect]) { readings[target] = frames }
    func read(_ target: String) -> CGRect? {
        lock.lock()
        defer { lock.unlock() }
        guard let frames = readings[target], let first = frames.first else { return nil }
        if frames.count > 1 { readings[target]?.removeFirst() }
        return first
    }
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
        delays: .init(staging: 0.03, correction: 0.05, look: 0.02, patience: 0.6, firstRetry: 0.03, secondRetry: 0.03),
        send: { apps.answer($0, $1) }, read: { apps.read($0) }, report: { apps.note($0, $1, $2) })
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

    // An app that animates its resize is left to finish; one stopped halfway is asked again.
    let wide = at(100, width: 700)
    apps.show("animated", [CGRect(x: 100, y: 45, width: 660, height: 795), wide])
    move("animated", app: 9, wide, resize: true)
    Thread.sleep(forTimeInterval: 0.3)
    XCTAssertEqual(apps.steps("animated"), [.size(wide.size)])
    apps.show("halfway", [CGRect(x: 100, y: 45, width: 660, height: 795)])
    move("halfway", app: 10, wide, resize: true)
    settle { !writer.isUnfinished("halfway") }
    // It never complies: asked a limited number of times, then left in its place.
    XCTAssertEqual(
        apps.steps("halfway"),
        [.size(wide.size), .size(wide.size), .position(wide.origin), .size(wide.size), .position(wide.origin)])

    // An app that keeps its own size but is in place is asked twice, and not moved.
    apps.show("fixedSize", [at(100, width: 660)])
    move("fixedSize", app: 13, wide, resize: true)
    settle { !writer.isUnfinished("fixedSize") }
    XCTAssertEqual(apps.steps("fixedSize"), [.size(wide.size), .size(wide.size)])

    // Restoring waits until the last step is sent, however the app takes its size.
    let short = CGRect(x: 100, y: 45, width: 660, height: 795)
    let off = CGRect(x: 90, y: 40, width: 700, height: 800)
    apps.show("back", [short, short, off, off, wide])
    move("back", app: 11, wide, resize: true, wait: true)
    XCTAssertFalse(writer.isOpen("back"))
    XCTAssertTrue(writer.isUnfinished("back"))
    settle { !writer.isUnfinished("back") }
    XCTAssertEqual(apps.steps("back"), [.size(wide.size), .size(wide.size), .position(wide.origin)])
    move("back", app: 11, wide, resize: true, wait: true)
    writer.cancelAll()
    XCTAssertFalse(writer.isUnfinished("back"))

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
    XCTAssertTrue(feedback.isSettling("a", time: 12.3))
    XCTAssertFalse(feedback.isSettling("a", time: 12.7))
    XCTAssertFalse(feedback.isSettling("b", time: 12.3))
    print("PASS: a slow app delays only its own windows, and every window ends at its newest frame and size")
}

/// Safari as measured: it animates moves and resizes, each stopping the other where it is.
private final class AnimatingApp {
    private let lock = NSLock()
    private let duration: Double
    private var from: CGRect, to: CGRect, began = Date.distantPast
    init(_ frame: CGRect, duration: Double) { (from, to, self.duration) = (frame, frame, duration) }
    private var shown: CGRect {
        let t = min(1, Date().timeIntervalSince(began) / duration)
        func mix(_ a: CGFloat, _ b: CGFloat) -> CGFloat { a + (b - a) * t }
        return CGRect(
            x: mix(from.minX, to.minX), y: mix(from.minY, to.minY), width: mix(from.width, to.width),
            height: mix(from.height, to.height))
    }
    var frame: CGRect {
        lock.lock()
        defer { lock.unlock() }
        return shown
    }
    func take(_ step: WindowWriter<String>.Step) {
        lock.lock()
        defer { lock.unlock() }
        from = shown
        switch step {
        case .position(let origin): to = CGRect(origin: origin, size: from.size)
        case .size(let size): to = CGRect(origin: from.origin, size: size)
        }
        began = Date()
    }
}

/// However an animating app is moved while it resizes, it ends at the frame asked for.
func animatedResizeChecks() throws {
    let start = CGRect(x: 16, y: 44, width: 1736, height: 979)
    let goal = CGRect(x: 40, y: 46, width: 1527, height: 1018)
    let screens = [CGRect(x: 0, y: 0, width: 1920, height: 1080)]
    // Quick, as measured, and slower than any fixed wait would allow for.
    for duration in [0.05, 0.25, 0.9] {
        for moves in [0, 1, 25] {
            let app = AnimatingApp(start, duration: duration)
            let writer = WindowWriter<String>(
                send: { app.take($1); return .done }, read: { _ in app.frame }, report: { _, _, _ in })
            writer.move("s", app: 1, target: "s", from: start, to: goal, resize: true, screens: screens)
            var last = goal
            // A scroll begins while the window is still resizing.
            Thread.sleep(forTimeInterval: 0.1)
            for i in 0..<moves {
                last.origin.x = goal.minX - Double(i + 1) * 9
                writer.move("s", app: 1, target: "s", from: goal, to: last, resize: false, screens: screens)
                Thread.sleep(forTimeInterval: 0.008)
            }
            let end = Date().addingTimeInterval(6)
            while writer.isUnfinished("s"), Date() < end { Thread.sleep(forTimeInterval: 0.01) }
            let ended = app.frame
            XCTAssertFalse(writer.isUnfinished("s"))
            XCTAssertTrue(abs(ended.width - last.width) <= 1 && abs(ended.height - last.height) <= 1)
            XCTAssertTrue(abs(ended.minX - last.minX) <= 1 && abs(ended.minY - last.minY) <= 1)
        }
    }
    // Apps that limit a size to the room the window has: Claude to the screen's right edge,
    // cmux so that 24 points stay in view on the left. Measured on 0.2.34.
    func limited(_ size: CGSize, at origin: CGPoint) -> CGSize {
        CGSize(width: origin.x < 0 ? max(size.width, 24 - origin.x) : min(size.width, 1920 - origin.x), height: size.height)
    }
    for (from, to) in [
        (CGRect(x: 797, y: 46, width: 1107, height: 1018), CGRect(x: 607, y: 46, width: 1385, height: 1018)),
        (CGRect(x: 16, y: 46, width: 1840, height: 960), CGRect(x: -832, y: 46, width: 838, height: 1018)),
    ] {
        let app = AnimatingApp(from, duration: 0.01)
        let writer = WindowWriter<String>(
            send: { _, step in
                if case .size(let size) = step { app.take(.size(limited(size, at: app.frame.origin))) } else { app.take(step) }
                return .done
            }, read: { _ in app.frame }, report: { _, _, _ in })
        writer.move("s", app: 1, target: "s", from: from, to: to, resize: true, screens: screens)
        let end = Date().addingTimeInterval(6)
        while writer.isUnfinished("s"), Date() < end { Thread.sleep(forTimeInterval: 0.01) }
        Thread.sleep(forTimeInterval: 0.05)
        XCTAssertEqual(app.frame, to)
    }
    let two = [CGRect(x: 0, y: 0, width: 1920, height: 1080), CGRect(x: 1920, y: 1080, width: 1600, height: 900)]
    XCTAssertEqual(placeOnScreen(CGRect(x: 100, y: 46, width: 900, height: 1000), screens: two), nil)
    XCTAssertEqual(placeOnScreen(CGRect(x: 1700, y: 46, width: 900, height: 1000), screens: two), CGPoint(x: 1020, y: 46))
    XCTAssertEqual(placeOnScreen(CGRect(x: -899, y: 46, width: 900, height: 1000), screens: two), CGPoint(x: 0, y: 46))
    XCTAssertEqual(placeOnScreen(CGRect(x: 3519, y: 1100, width: 900, height: 800), screens: two), CGPoint(x: 2620, y: 1100))

    // Taken hold of partway: nothing more is asked of it.
    let app = AnimatingApp(start, duration: 0.5)
    let writer = WindowWriter<String>(
        send: { app.take($1); return .done }, read: { _ in app.frame }, report: { _, _, _ in })
    writer.move("s", app: 1, target: "s", from: goal, to: goal, resize: true, screens: screens)
    Thread.sleep(forTimeInterval: 0.1)
    writer.letGo("s")
    XCTAssertFalse(writer.isUnfinished("s"))
    app.take(.size(CGSize(width: 900, height: 700)))
    Thread.sleep(forTimeInterval: 1.2)
    XCTAssertEqual(app.frame.size, CGSize(width: 900, height: 700))
    print("PASS: a window that animates its resize ends at its size, even when moved partway or slow")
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
