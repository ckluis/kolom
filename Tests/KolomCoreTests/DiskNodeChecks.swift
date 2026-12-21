import Foundation
import KolomCore

/// A node held after its folder is freed must not lead to the freed folder.
func diskNodeChecks() throws {
    let root = DiskNode(name: "/r", role: .folder)
    func add() -> DiskNode {
        let junk = DiskNode(name: "junk", role: .folder)
        root.adopt(junk)
        let cache = DiskNode(name: "cache", role: .folder)
        junk.adopt(cache)
        return cache
    }
    let kept = add()
    XCTAssertEqual(kept.path, "/r/junk/cache")
    root.remove(root.child(named: "junk")!)
    XCTAssertTrue(kept.parent == nil)
    XCTAssertEqual(kept.lineage.count, 1)
    // One that moved to another folder keeps its new parent.
    var old: DiskNode? = DiskNode(name: "old", role: .folder)
    old!.adopt(kept)
    root.adopt(kept)
    old = nil
    XCTAssertTrue(kept.parent === root)
    print("PASS: a node outliving its removed folder no longer points at it")
}
