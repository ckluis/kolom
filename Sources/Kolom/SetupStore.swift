import CoreSpotlight
import Foundation
import KolomCore
import UniformTypeIdentifiers

/// The saved setups, in setups.json beside Kolom's other records. Window titles are kept
/// in it to tell an app's windows apart; the file is readable by this user only.
final class SetupStore {
    private let url: URL
    private(set) var setups: [SavedSetup] = []
    /// Spotlight lists them, except in a smoke run.
    private let indexed: Bool
    static let domain = "io.github.ckluis.kolom.setups"

    init(storage: URL, indexed: Bool) {
        url = storage.appendingPathComponent("setups.json")
        self.indexed = indexed
        guard let data = try? Data(contentsOf: url) else { return }
        if let saved = try? JSONDecoder().decode([SavedSetup].self, from: data) {
            setups = saved
            index()
        } else {
            // Not readable by this version: set aside, never written over.
            try? FileManager.default.moveItem(
                at: url, to: storage.appendingPathComponent("setups-unreadable-\(Int(Date().timeIntervalSince1970)).json"))
        }
    }
    var names: [String] { setups.map(\.name) }
    subscript(name: String) -> SavedSetup? { setups.first { $0.name == name } }

    /// Returns false, and changes nothing, when it could not be written.
    func save(_ setup: SavedSetup) -> Bool {
        var next = setups
        if let i = next.firstIndex(where: { $0.name == setup.name }) { next[i] = setup } else { next.append(setup) }
        return write(next)
    }
    func delete(_ name: String) -> Bool { write(setups.filter { $0.name != name }) }

    private func write(_ next: [SavedSetup]) -> Bool {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(next), (try? data.write(to: url, options: .atomic)) != nil else { return false }
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        setups = next
        index()
        return true
    }
    private func index() {
        guard indexed, CSSearchableIndex.isIndexingAvailable() else { return }
        let items = setups.map { setup in
            let about = CSSearchableItemAttributeSet(contentType: .item)
            about.title = "Set up \(setup.name)"
            about.contentDescription = "Kolom · " + setup.apps.map(\.name).formatted(.list(type: .and))
            about.keywords = ["Kolom", "setup", setup.name]
            let item = CSSearchableItem(uniqueIdentifier: setup.name, domainIdentifier: Self.domain, attributeSet: about)
            item.expirationDate = .distantFuture
            return item
        }
        CSSearchableIndex.default().deleteSearchableItems(withDomainIdentifiers: [Self.domain]) { _ in
            if !items.isEmpty { CSSearchableIndex.default().indexSearchableItems(items) }
        }
    }
}
