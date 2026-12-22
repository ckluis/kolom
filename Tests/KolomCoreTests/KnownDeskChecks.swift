import CoreGraphics
import Foundation
import KolomCore

/// 2026-12-22: two LGs reconnected and macOS put them back corner to corner, as Kolom had left
/// them. Kolom did not know the desk under their new numbers and carried the pointer nowhere,
/// so it was stuck on one display, also after quitting.
func knownDeskChecks() throws {
    let size = CGSize(width: 3008, height: 1692)
    func at(_ x: Double, _ y: Double) -> CGRect { CGRect(origin: CGPoint(x: x, y: y), size: size) }
    let corner: [UInt32: CGRect] = [9: at(0, 0), 8: at(-3008, 1692)]
    let row: [UInt32: CGRect] = [9: at(0, 0), 8: at(3008, 0)]
    XCTAssertTrue(!displaysAreReachable(corner) && displaysAreReachable(row) && displaysAreReachable([1: at(0, 0)]))
    XCTAssertTrue(displaysAreReachable([1: at(0, 0), 2: at(-1500, 1692), 3: at(3008, 900)]))
    XCTAssertTrue(!displaysAreReachable([1: at(0, 0), 2: at(3008, 0), 3: at(6016, 1692)]))

    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("kolom-desks-\(getpid())")
    defer { try? FileManager.default.removeItem(at: folder) }
    var current = corner
    var scopes: [CGConfigureOption] = []
    var uuids: [UInt32: String] = [9: "LG1", 8: "LG2"]
    var mirrored = false
    func arrangement(_ session: String) -> DisplayArrangement {
        DisplayArrangement(
            read: { current },
            write: { frames, scope in
                scopes.append(scope)
                current = frames
                return .success
            }, primary: { current.first { $0.value.origin == .zero }!.key }, mirrored: { _ in mirrored }, identify: { uuids[$0] },
            stateURL: folder.appendingPathComponent("display-arrangement.json"), sessionID: session)
    }
    // Never seen: the pointer can cross all the same, and quitting leaves no corners.
    var desks = arrangement("one")
    _ = desks.reconcile()
    XCTAssertTrue(desks.isolated && displaysAreReachable(desks.desk))
    XCTAssertTrue(
        displayPointerDestination(
            x: 0, y: 800, deltaX: -5, deltaY: 0, technical: desks.pointerMaps.technical, desk: desks.pointerMaps.desk) != nil)
    XCTAssertTrue(desks.restore() && displaysAreReachable(current))
    XCTAssertEqual(scopes.last, .forSession)

    // Seen once as the user has it, then back corner to corner at another login, under other
    // numbers and another resolution: LG 2 is on the right again.
    current = row
    desks = arrangement("two")
    XCTAssertTrue(desks.reconcile())
    uuids = [4: "LG1", 5: "LG2"]
    current = [4: at(0, 0), 5: at(-3008, 1692)]
    desks = arrangement("three")
    _ = desks.reconcile()
    XCTAssertEqual(desks.desk, [4: at(0, 0), 5: at(3008, 0)])
    XCTAssertTrue(desks.isolated)
    XCTAssertTrue(desks.restore())
    XCTAssertEqual(current, [4: at(0, 0), 5: at(3008, 0)])
    XCTAssertEqual(scopes.last, .permanently)
    let small = CGSize(width: 1920, height: 1080)
    current = [4: CGRect(origin: .zero, size: small), 5: CGRect(origin: CGPoint(x: -1920, y: 1080), size: small)]
    desks = arrangement("four")
    _ = desks.reconcile()
    XCTAssertEqual(desks.desk[5], CGRect(origin: CGPoint(x: 1920, y: 0), size: small))

    // Reconnected while Kolom runs: the same.
    current = [4: at(0, 0)]
    _ = desks.reconcile()
    uuids = [4: "LG1", 7: "LG2"]
    current = [4: at(0, 0), 7: at(-3008, 1692)]
    _ = desks.reconcile()
    XCTAssertEqual(desks.desk[7], at(3008, 0))
    XCTAssertTrue(desks.isolated)

    // Not keeping displays apart, or mirroring some: corners left behind are put right.
    current = [4: at(0, 0), 7: at(-3008, 1692)]
    desks = arrangement("five")
    XCTAssertTrue(desks.restore() && displaysAreReachable(current))
    mirrored = true
    current = [4: at(0, 0), 7: at(-3008, 1692)]
    desks = arrangement("six")
    XCTAssertTrue(desks.reconcile() && displaysAreReachable(current) && !desks.isolated)
    // A lasting change now would make a temporary mirroring last as well.
    XCTAssertEqual(scopes.last, .forAppOnly)
    _ = desks.reconcile()
    XCTAssertTrue(desks.restore())
    XCTAssertEqual(scopes.last, .permanently)
    print("PASS: the pointer can always cross between displays, whatever arrangement macOS brings back")
}
