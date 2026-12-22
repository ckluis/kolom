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
    print("PASS: a window pushed onto another display is asked back several times, then left")
}
