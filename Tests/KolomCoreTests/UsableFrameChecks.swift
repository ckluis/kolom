import CoreGraphics
import KolomCore

func usableFrameChecks() {
    let screen = CGRect(x: 0, y: 0, width: 1920, height: 1080)
    let bottom = CGRect(x: 0, y: 90, width: 1920, height: 960)
    // A Dock that is always there keeps its room; one that hides gets none.
    XCTAssertEqual(usableFrame(visible: bottom, screen: screen, dockHides: false), bottom)
    XCTAssertEqual(
        usableFrame(visible: bottom, screen: screen, dockHides: true), CGRect(x: 0, y: 0, width: 1920, height: 1050))
    // At the side, and on a display away from the origin.
    let second = CGRect(x: -2560, y: -300, width: 2560, height: 1440)
    let left = CGRect(x: -2480, y: -300, width: 2480, height: 1410)
    XCTAssertEqual(usableFrame(visible: left, screen: second, dockHides: false), left)
    XCTAssertEqual(
        usableFrame(visible: left, screen: second, dockHides: true), CGRect(x: -2560, y: -300, width: 2560, height: 1410))
    // With the menu bar hidden as well, the whole screen.
    XCTAssertEqual(usableFrame(visible: screen, screen: screen, dockHides: true), screen)
    print("PASS: a Dock that hides itself takes no room from windows")
}
