import CoreGraphics
import Foundation
import KolomCore

/// Which presses can resize a window, how long a drag is remembered, and when a
/// resize has to be staged.
func resizeGestureChecks() throws {
    let frame = CGRect(x: 377, y: 46, width: 1258, height: 1018)
    let middle = frame.midY
    // macOS takes edge presses up to 3.75 points outside the frame.
    for x in [frame.maxX + 3.75, frame.maxX, frame.maxX - 11, frame.minX - 3.75, frame.minX + 11] {
        XCTAssertTrue(pressStartsWindowGesture(CGPoint(x: x, y: middle), frame: frame))
    }
    XCTAssertTrue(pressStartsWindowGesture(CGPoint(x: frame.midX, y: frame.maxY + 3), frame: frame))
    XCTAssertTrue(pressStartsWindowGesture(CGPoint(x: frame.midX, y: frame.minY + 100), frame: frame))
    XCTAssertFalse(pressStartsWindowGesture(CGPoint(x: frame.midX, y: middle), frame: frame))
    XCTAssertFalse(pressStartsWindowGesture(CGPoint(x: frame.maxX - 20, y: middle), frame: frame))

    var gesture = NativeGesture()
    gesture.press(on: "finder")
    XCTAssertEqual(gesture.released(at: 10), nil)
    gesture.release(at: 10)
    // Passes that could not judge it, or saw no change yet, do not use it up.
    XCTAssertEqual(gesture.released(at: 10.2), "finder")
    XCTAssertEqual(gesture.released(at: 10.9), "finder")
    XCTAssertEqual(gesture.released(at: 11.1), nil)
    gesture.press(on: "finder")
    gesture.release(at: 20)
    gesture.finish()
    XCTAssertEqual(gesture.released(at: 20.1), nil)
    // A press elsewhere replaces an earlier drag.
    gesture.press(on: "finder")
    gesture.release(at: 30)
    gesture.press(on: nil)
    gesture.release(at: 30.1)
    XCTAssertEqual(gesture.released(at: 30.2), nil)

    let screens = [CGRect(x: 0, y: 0, width: 1920, height: 1080), CGRect(x: 1920, y: 0, width: 1920, height: 1080)]
    // Dragging a column's edge past the screen's: same origin, never staged.
    let column = CGRect(x: 1264, y: 46, width: 640, height: 1018)
    for width in stride(from: 650.0, through: 900, by: 10) {
        XCTAssertFalse(
            resizeNeedsStaging(
                from: column, to: CGRect(x: 1264, y: 46, width: width, height: 1018), screens: screens))
    }
    // The lower window of a stack grows upward a little at a time as the divider moves.
    var lower = CGRect(x: 64, y: 563, width: 640, height: 501)
    for _ in 0..<20 {
        let next = CGRect(x: 64, y: lower.minY - 10, width: 640, height: lower.height + 10)
        XCTAssertFalse(resizeNeedsStaging(from: lower, to: next, screens: screens))
        lower = next
    }
    // A lower window taking the full height, and one changing display, still need room first.
    XCTAssertTrue(
        resizeNeedsStaging(
            from: CGRect(x: 64, y: 563, width: 640, height: 501), to: CGRect(x: 64, y: 46, width: 640, height: 1018),
            screens: screens))
    XCTAssertTrue(
        resizeNeedsStaging(
            from: column, to: CGRect(x: 2000, y: 46, width: 640, height: 1018), screens: screens))
    print(
        "PASS: edge presses just outside a window count, a drag is kept until adopted, and handle drags are never staged"
    )
}
