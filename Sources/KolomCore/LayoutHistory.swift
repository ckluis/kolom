import Foundation

extension Workspace {
    /// Same windows in the same places at the same sizes, whatever is in view or in use.
    public func sameLayout(as other: Workspace) -> Bool {
        columns.count == other.columns.count
            && zip(columns, other.columns).allSatisfy { a, b in
                abs(a.width - b.width) < 0.5 && a.tiles.count == b.tiles.count
                    && zip(a.tiles, b.tiles).allSatisfy { $0.id == $1.id && abs($0.weight - $1.weight) < 0.001 }
            }
    }
}

/// Puts windows where an earlier or saved arrangement has them. Only windows that are in
/// `current` now are placed. Those the arrangement does not know keep their size and stay
/// after the column they follow now, or go to the end when `othersLast`. No window is
/// lost or shown twice, and displays the arrangement does not mention keep the rest.
public func rearranged(
    _ wanted: [String: Workspace], in current: [String: Workspace], othersLast: Bool = false
) -> [String: Workspace] {
    let live = Set(current.values.flatMap(\.windowIDs))
    var placed: Set<String> = []
    var strips: [String: Workspace] = [:]
    for (display, strip) in wanted.sorted(by: { $0.key < $1.key }) {
        var strip = strip
        for i in strip.columns.indices { strip.columns[i].tiles.removeAll { !live.contains($0.id) || !placed.insert($0.id).inserted } }
        strip.columns.removeAll { $0.tiles.isEmpty }
        strips[display] = strip
    }
    var result = current
    for (display, now) in current {
        var rest = now
        for i in rest.columns.indices { rest.columns[i].tiles.removeAll { placed.contains($0.id) } }
        rest.columns.removeAll { $0.tiles.isEmpty }
        guard var strip = strips[display] else {
            if let focus = rest.focus, placed.contains(focus) { rest.focus = rest.windowIDs.first }
            result[display] = rest
            continue
        }
        var used = Set(strip.columns.map(\.id))
        for var column in rest.columns {
            let own = now.columns.firstIndex { $0.id == column.id } ?? 0
            // A window that joined an old column since is now a column of its own.
            if !used.insert(column.id).inserted { column.id = UUID() }
            let before = othersLast ? nil : now.columns[..<own].reversed().lazy.flatMap(\.tiles).compactMap { strip.columnIndex($0.id) }.first
            strip.columns.insert(column, at: othersLast ? strip.columns.count : before.map { $0 + 1 } ?? 0)
        }
        if strip.focus.map({ strip.columnIndex($0) == nil }) ?? true {
            strip.focus = now.focus.flatMap { strip.columnIndex($0) == nil ? nil : $0 } ?? strip.windowIDs.first
        }
        result[display] = strip
    }
    return result
}

/// What was done to the layout, newest last, so it can be taken back. An entry holds the
/// strips that changed as they were before. It lives only as long as the session.
public struct LayoutHistory {
    public struct Change {
        /// Completes "Undid …": "moving Slack".
        public var name: String
        var before: [String: Workspace]
        /// The Space each of those displays showed.
        var spaces: [String: UInt64]
        var time: Double
    }
    enum Item {
        case change(Change)
        /// Something that cannot be taken back, with what to say about it.
        case fixed(String)
        /// A Terminal grid made by asking; it has an undo of its own.
        case grid
    }
    public enum Outcome {
        case done(name: String, layout: [String: Workspace])
        case fixed(String)
        case grid
        /// Its display is gone or shows another desktop.
        case elsewhere(name: String)
        case nothing
    }
    private var items: [Item] = []
    private var undone: [Change] = []
    private var grouping = false
    private var groupStarted = false
    static let limit = 40
    public init() {}

    public var isEmpty: Bool { items.isEmpty }

    /// `continuous`: one of many small steps, as from a slider; those become one change.
    public mutating func record(
        _ name: String, before: [String: Workspace], after: [String: Workspace], spaces: [String: UInt64], at time: Double,
        continuous: Bool = false
    ) {
        let changed = before.filter { display, strip in after[display].map { !strip.sameLayout(as: $0) } ?? true }
        guard !changed.isEmpty else { return }
        undone = []
        if case .change(var last)? = items.last,
            grouping ? groupStarted : continuous && last.name == name && time - last.time < 1
        {
            last.before.merge(changed) { first, _ in first }
            last.spaces.merge(spaces.filter { changed[$0.key] != nil }) { first, _ in first }
            last.time = time
            if grouping, last.name != name { last.name = "those changes" }
            items[items.count - 1] = .change(last)
            return
        }
        groupStarted = grouping
        add(.change(Change(name: name, before: changed, spaces: spaces.filter { changed[$0.key] != nil }, time: time)))
    }
    public mutating func noteFixed(_ message: String) {
        undone = []
        groupStarted = false
        add(.fixed(message))
    }
    public mutating func noteGrid() {
        undone = []
        groupStarted = false
        add(.grid)
    }
    /// The newest grid was taken back by name.
    public mutating func forgetGrid() {
        if let i = items.lastIndex(where: { if case .grid = $0 { true } else { false } }) { items.remove(at: i) }
    }
    /// What happens until `endGroup` was asked for in one go, and is taken back in one go.
    public mutating func beginGroup() {
        grouping = true
        groupStarted = false
    }
    public mutating func endGroup() { grouping = false }
    public mutating func reset() { self = LayoutHistory() }

    public mutating func undo(_ current: [String: Workspace], spaces: [String: UInt64], at time: Double) -> Outcome {
        while let item = items.last {
            switch item {
            case .fixed(let message):
                items.removeLast()
                return .fixed(message)
            case .grid:
                items.removeLast()
                return .grid
            case .change(let change):
                guard Self.reachable(change, current, spaces) else { return .elsewhere(name: change.name) }
                items.removeLast()
                // Nothing left of it, for instance because its windows closed: the one before.
                guard let (layout, reverse) = Self.apply(change, current, spaces, time) else { continue }
                undone.append(reverse)
                return .done(name: change.name, layout: layout)
            }
        }
        return .nothing
    }
    public mutating func redo(_ current: [String: Workspace], spaces: [String: UInt64], at time: Double) -> Outcome {
        while let change = undone.last {
            guard Self.reachable(change, current, spaces) else { return .elsewhere(name: change.name) }
            undone.removeLast()
            guard let (layout, reverse) = Self.apply(change, current, spaces, time) else { continue }
            add(.change(reverse))
            return .done(name: change.name, layout: layout)
        }
        return .nothing
    }
    private mutating func add(_ item: Item) {
        items.append(item)
        if items.count > Self.limit { items.removeFirst(items.count - Self.limit) }
    }
    private static func reachable(_ change: Change, _ current: [String: Workspace], _ spaces: [String: UInt64]) -> Bool {
        change.before.keys.allSatisfy { current[$0] != nil && change.spaces[$0] == spaces[$0] }
    }
    private static func apply(
        _ change: Change, _ current: [String: Workspace], _ spaces: [String: UInt64], _ time: Double
    ) -> ([String: Workspace], Change)? {
        let layout = rearranged(change.before, in: current)
        let changed = current.filter { display, strip in layout[display].map { !strip.sameLayout(as: $0) } ?? true }
        guard !changed.isEmpty else { return nil }
        return (
            layout,
            Change(name: change.name, before: changed, spaces: spaces.filter { changed[$0.key] != nil }, time: time)
        )
    }
}
