import Foundation

/// An arrangement kept under a name: which apps' windows, in what order and at what share
/// of which screen. Documents and tabs are not part of it.
public struct SavedSetup: Codable, Equatable {
    public struct Window: Codable, Equatable {
        /// Its identity when it was saved, which holds until its app quits.
        public var id: String
        public var bundleID: String
        public var app: String
        public var title: String
        public var weight: Double
    }
    public struct Strip: Codable, Equatable {
        public var display: String
        /// Its place on the desk, from 1, for when that very display is not there.
        public var number: Int
        public var columns: [SetupColumn]
    }
    public struct SetupColumn: Codable, Equatable {
        /// Of the screen, counting one gap on both, so halves stay halves at any gap.
        public var share: Double
        public var windows: [Window]
        public var grid: UUID?
        public var gridName: String?
        public var gridRows: Int?
    }
    /// A window that is open now.
    public struct Live {
        public var id: String
        public var bundleID: String
        public var app: String
        public var title: String
        public init(id: String, bundleID: String, app: String, title: String) {
            self.id = id
            self.bundleID = bundleID
            self.app = app
            self.title = title
        }
    }
    public var name: String
    public var strips: [Strip]

    /// `displays` in desk order, with the width columns have there.
    public init(
        name: String, workspaces: [String: Workspace], displays: [(id: String, width: Double)], windows: [String: Live],
        gap: Double = StripGap.width
    ) {
        self.name = name
        strips = displays.enumerated().compactMap { index, display in
            let columns = (workspaces[display.id]?.columns ?? []).compactMap { column -> SetupColumn? in
                let kept = column.tiles.compactMap { tile in
                    windows[tile.id].map {
                        Window(id: tile.id, bundleID: $0.bundleID, app: $0.app, title: $0.title, weight: tile.weight)
                    }
                }
                guard !kept.isEmpty, display.width > 0 else { return nil }
                return SetupColumn(
                    share: (column.width + gap) / (display.width + gap), windows: kept, grid: column.gridID,
                    gridName: column.gridName, gridRows: column.gridRows)
            }
            return columns.isEmpty ? nil : Strip(display: display.id, number: index + 1, columns: columns)
        }
    }

    public var windows: [Window] { strips.flatMap { $0.columns.flatMap(\.windows) } }
    /// Its apps, each once, in strip order.
    public var apps: [(bundleID: String, name: String)] {
        var seen: Set<String> = []
        return windows.filter { seen.insert($0.bundleID).inserted }.map { ($0.bundleID, $0.app) }
    }
    public func count(of bundleID: String) -> Int { windows.filter { $0.bundleID == bundleID }.count }

    /// The connected display each strip goes to: its own, else the one in the same place on
    /// the desk, else the first.
    public func targets(_ displays: [String]) -> [String: String] {
        var result: [String: String] = [:]
        for strip in strips where displays.contains(strip.display) { result[strip.display] = strip.display }
        for strip in strips where result[strip.display] == nil {
            let there = displays.indices.contains(strip.number - 1) ? displays[strip.number - 1] : nil
            result[strip.display] = there.flatMap { result.values.contains($0) ? nil : $0 } ?? displays.first
        }
        return result
    }

    /// The strips it asks for with the windows open now. The same window is preferred, then
    /// one with the same title, then any of that app. Second: the apps' windows it found none for.
    public func arrangement(
        live: [Live], displays: [(id: String, width: Double)], gap: Double = StripGap.width
    ) -> (strips: [String: Workspace], missing: [Window]) {
        let wanted = windows
        var free = live
        var chosen = [String?](repeating: nil, count: wanted.count)
        for fits in [
            { (w: Window, l: Live) in w.id == l.id }, { w, l in !w.title.isEmpty && w.title == l.title }, { _, _ in true },
        ] as [(Window, Live) -> Bool] {
            for i in wanted.indices where chosen[i] == nil {
                guard let found = free.firstIndex(where: { $0.bundleID == wanted[i].bundleID && fits(wanted[i], $0) }) else { continue }
                chosen[i] = free.remove(at: found).id
            }
        }
        let targets = targets(displays.map(\.id))
        var result: [String: Workspace] = [:]
        var grids: [UUID: UUID] = [:]
        var index = 0
        for strip in strips {
            guard let target = targets[strip.display], let display = displays.first(where: { $0.id == target }) else {
                index += strip.columns.reduce(0) { $0 + $1.windows.count }
                continue
            }
            for saved in strip.columns {
                var tiles: [Tile] = []
                for window in saved.windows {
                    if let id = chosen[index] { tiles.append(Tile(id, weight: window.weight)) }
                    index += 1
                }
                guard !tiles.isEmpty else { continue }
                var column = Column(width: max(260, min(1, saved.share) * (display.width + gap) - gap), tiles: tiles)
                if let grid = saved.grid {
                    // A new grid each time, so that taking one back leaves the other.
                    column.gridID = grids[grid] ?? UUID()
                    grids[grid] = column.gridID
                    column.gridName = saved.gridName
                    column.gridRows = saved.gridRows
                }
                result[target, default: Workspace()].columns.append(column)
            }
        }
        return (result, zip(wanted, chosen).filter { $0.1 == nil }.map(\.0))
    }
}

/// The saved setup a person means: "writing" is Writing.
public func matchSetup(_ name: String, in names: [String]) -> String? {
    names.first { $0.compare(name, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame } ?? matchApp(name, in: names)
}
/// A name as kept: one line, no quotes or closing full stop, starting with a capital.
public func setupName(_ text: String) -> String {
    let words = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    let bare = String(words.prefix(40)).trimmingCharacters(in: .whitespaces.union(CharacterSet(charactersIn: ".,!?\"“”'‘’")))
    return bare.prefix(1).uppercased() + bare.dropFirst()
}

/// What a kolom:// link asks for. Any app or web page can open one, so links only do what
/// can be taken back: show a saved setup, undo, or fill in the bar for the user to send.
public enum KolomLink: Equatable {
    case setUp(String), undo, ask(String)
    public init?(_ url: URL) {
        guard url.scheme?.lowercased() == "kolom" else { return nil }
        let name = url.path.split(separator: "/").joined(separator: "/")
        switch url.host?.lowercased() {
        case "setup" where !name.isEmpty && name.count <= 80: self = .setUp(name)
        case "undo" where name.isEmpty: self = .undo
        case "ask":
            let text = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "text" }?.value ?? ""
            self = .ask(String(text.split(whereSeparator: \.isNewline).joined(separator: " ").prefix(300)))
        default: return nil
        }
    }
    public static func setup(_ name: String) -> String {
        "kolom://setup/" + (name.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "")
    }
}
