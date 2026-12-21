import CoreGraphics
import Foundation
import KolomCore

/// When the periodic check may skip asking every app about its windows.
func quietGateChecks() throws {
    let safari = ShownWindow(number: 51, pid: 1218, frame: CGRect(x: 64, y: 46, width: 1500, height: 1018))
    let finder = ShownWindow(number: 99, pid: 1237, frame: CGRect(x: 1580, y: 46, width: 640, height: 1018))
    let desk = DesktopSignature(windows: [safari, finder], frontmost: 1218)
    func needs(
        _ gate: QuietGate, _ now: DesktopSignature, _ time: Double, pending: Bool = false, scrolling: Bool = false
    ) -> Bool { gate.needsPass(now, at: time, pending: pending, scrolling: scrolling) }

    XCTAssertTrue(needs(QuietGate(), desk, 100, scrolling: true))
    var gate = QuietGate()
    gate.passed(desk, at: 100)
    // An app may list a window later than the WindowServer shows it.
    XCTAssertTrue(needs(gate, desk, 101.5))
    gate.passed(desk, at: 104.5)
    XCTAssertFalse(needs(gate, desk, 106))
    XCTAssertTrue(needs(gate, desk, 106, pending: true))
    // Never longer than the limit, not even while scrolling.
    XCTAssertFalse(needs(gate, desk, 119))
    XCTAssertTrue(needs(gate, desk, 119.5))
    XCTAssertTrue(needs(gate, desk, 119.5, scrolling: true))
    // A clock set back must not silence it.
    XCTAssertTrue(needs(gate, desk, 50))

    var moved = finder
    moved.frame.size.width = 700
    for changed in [
        DesktopSignature(windows: [safari], frontmost: 1218),  // closed, hidden or minimized
        DesktopSignature(windows: [safari, moved], frontmost: 1218),
        DesktopSignature(windows: [finder, safari], frontmost: 1218),  // raised
        DesktopSignature(windows: [safari, finder], frontmost: 1237),
    ] {
        XCTAssertTrue(needs(gate, changed, 106))
        XCTAssertFalse(needs(gate, changed, 106, scrolling: true))
    }
    // A pass that moves windows itself is followed by another that checks them.
    let after = DesktopSignature(windows: [safari, moved], frontmost: 1218)
    gate.passed(desk, at: 110)
    XCTAssertTrue(needs(gate, after, 111.5))
    gate.passed(after, at: 111.5)
    XCTAssertTrue(needs(gate, after, 113))
    XCTAssertFalse(needs(gate, after, 117))

    var ticks = 0
    var idle = QuietGate()
    for tick in 0..<400 {
        let time = Double(tick) * 1.5
        if needs(idle, desk, time) {
            idle.passed(desk, at: time)
            ticks += 1
        }
    }
    XCTAssertTrue(ticks <= 44)

    // A missing window keeps full passes going until its grace has been acted on.
    var absence = AbsenceTracker()
    XCTAssertFalse(absence.isCounting(now: 0))
    _ = absence.retained(previous: ["a"], discovered: [], now: 10, isAlive: { _ in true }, isFullScreen: { _ in true })
    XCTAssertTrue(absence.isCounting(now: 21))
    XCTAssertFalse(absence.isCounting(now: 24))
    print("PASS: idle checks stop at an unchanged screen, resume on any change, and never wait longer than 15 s")
}
