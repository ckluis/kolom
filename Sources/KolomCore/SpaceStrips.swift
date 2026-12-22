import Foundation

/// Every Space of every display has its own strip, like another display: its own
/// columns, widths and order. The strip a display shows lives in Kolom's
/// workspaces; the strips of Spaces not shown wait here and swap in when their
/// Space is shown again. Their windows are left alone meanwhile.
public struct SpaceStrips: Codable, Equatable {
    /// What a display shows and has, from the WindowServer.
    public struct Shown: Equatable {
        public var current: UInt64
        /// Its Spaces in Mission Control order.
        public var ordered: [UInt64]
        public init(current: UInt64, ordered: [UInt64]) {
            self.current = current
            self.ordered = ordered.contains(current) ? ordered : ordered + [current]
        }
    }

    /// The Space each display shows.
    public private(set) var shown: [String: UInt64] = [:]
    /// Each display's Spaces in order, to follow a reconnect that renumbers them.
    public private(set) var order: [String: [UInt64]] = [:]
    /// Strips of Spaces not shown, by display and Space.
    public internal(set) var stashed: [String: [UInt64: Workspace]] = [:]

    /// The displays connected at the last reading. The others keep their entries above for
    /// when they return, but show nothing meanwhile.
    private var connected: Set<String> = []
    private enum CodingKeys: String, CodingKey { case shown, order, stashed }
    public static func == (a: SpaceStrips, b: SpaceStrips) -> Bool {
        a.shown == b.shown && a.order == b.order && a.stashed == b.stashed
    }

    public init() {}

    public var isEmpty: Bool { shown.isEmpty }

    /// Windows waiting in strips not shown.
    public var elsewhere: Set<String> {
        Set(stashed.values.flatMap { $0.values.flatMap(\.windowIDs) })
    }

    /// The Space a waiting window's strip belongs to.
    public func space(of id: String) -> (display: String, space: UInt64)? {
        for (display, strips) in stashed {
            for (space, strip) in strips where strip.windowIDs.contains(id) { return (display, space) }
        }
        return nil
    }

    /// Starts from what each display shows; strips kept from before (a restart)
    /// stay for Spaces that still exist. The strips in `workspaces` are of the Spaces shown
    /// when they were saved: a display that shows another one now gets that one's.
    @discardableResult
    public mutating func start(_ current: [String: Shown], workspaces: inout [String: Workspace]) -> Set<String> {
        let swapped = update(current, workspaces: &workspaces)
        for (display, now) in current { stashed[display]?[now.current] = nil }
        prune()
        return swapped
    }
    /// With no strips on screen yet.
    public mutating func start(_ current: [String: Shown]) {
        var none: [String: Workspace] = [:]
        start(current, workspaces: &none)
    }

    /// Brings strips up to date with the Spaces shown. For each display whose Space
    /// changed, its strip in `workspaces` is put away and the shown Space's strip
    /// (empty if new) takes its place. Returns those displays. A display not listed
    /// (disconnected) keeps its strips for when it returns.
    @discardableResult
    public mutating func update(_ current: [String: Shown], workspaces: inout [String: Workspace]) -> Set<String> {
        connected = Set(current.keys)
        var changed: Set<String> = []
        for (display, now) in current {
            renumber(display, to: now)
            defer { order[display] = now.ordered }
            guard let before = shown[display] else {
                // A display seen for the first time: it shows what it shows.
                shown[display] = now.current
                continue
            }
            guard before != now.current else { continue }
            // The shown Space is gone. Leaving full screen removes the full-screen Space
            // as macOS shows the Space beneath it; when Kolom reads the Spaces after that,
            // the Space it came from is no longer listed. That Space's strip waits here:
            // it returns as it was, with any windows of the strip on screen after it
            // (2026-11-11: read the other way, cmux and Safari came back at 640 points).
            // With no strip waiting (a Space renumbered with no way to match it), the
            // strip on screen is that same place; keep it.
            guard now.ordered.contains(before) else {
                shown[display] = now.current
                guard var returning = stashed[display]?.removeValue(forKey: now.current) else { continue }
                let outgoing = workspaces[display] ?? Workspace()
                var known = Set(returning.windowIDs)
                for var column in outgoing.columns {
                    column.tiles.removeAll { !known.insert($0.id).inserted }
                    if !column.tiles.isEmpty { returning.columns.append(column) }
                }
                workspaces[display] = returning
                changed.insert(display)
                continue
            }
            let outgoing = workspaces[display] ?? Workspace()
            if !outgoing.windowIDs.isEmpty { stashed[display, default: [:]][before] = outgoing }
            workspaces[display] = stashed[display]?.removeValue(forKey: now.current) ?? Workspace()
            shown[display] = now.current
            changed.insert(display)
        }
        prune()
        return changed
    }

    /// The connected display a Space belongs to, if known. Displays share Space numbers
    /// over time: one unplugged long ago can have the same Space 1 on record.
    public func display(of space: UInt64) -> String? {
        order.first { connected.contains($0.key) && $0.value.contains(space) }?.key
            ?? shown.first { connected.contains($0.key) && $0.value == space }?.key
    }

    /// Whether a Space is shown on some connected display.
    public func isShown(_ space: UInt64) -> Bool {
        shown.contains { connected.contains($0.key) && $0.value == space }
    }

    /// Puts a window that the WindowServer says is on Spaces not shown into the waiting strip
    /// of the first (as its own column), unless one of them already has it, and takes it out of
    /// strips of Spaces it is not on. Returns false when a Space is shown or none is known.
    @discardableResult
    public mutating func wait(_ id: String, on spaces: [UInt64]) -> Bool {
        guard !spaces.contains(where: isShown) else { return false }
        let places = spaces.compactMap { space in display(of: space).map { (display: $0, space: space) } }
        guard let first = places.first else { return false }
        claim([id], alsoOn: [id: Set(spaces)])
        if places.contains(where: { stashed[$0.display]?[$0.space]?.windowIDs.contains(id) == true }) { return true }
        var strip = stashed[first.display]?[first.space] ?? Workspace()
        strip.reconcile(strip.windowIDs + [id], defaultWidth: 640)
        stashed[first.display, default: [:]][first.space] = strip
        return true
    }
    @discardableResult
    public mutating func wait(_ id: String, on space: UInt64) -> Bool { wait(id, on: [space]) }

    /// Windows on a Space shown leave any waiting strip (a window moved there with
    /// Mission Control joins the strip it is in now), except those of other Spaces they are
    /// on as well: a window on every desktop has its own place on each.
    public mutating func claim(_ listed: Set<String>, alsoOn shared: [String: Set<UInt64>] = [:]) {
        for (display, strips) in stashed {
            for (space, strip) in strips {
                let gone = Set(strip.windowIDs).intersection(listed).filter { shared[$0]?.contains(space) != true }
                guard !gone.isEmpty else { continue }
                var kept = strip
                for id in gone { kept.remove(id) }
                stashed[display]?[space] = kept.windowIDs.isEmpty ? nil : kept
            }
        }
        prune()
    }

    /// Windows that closed leave their waiting strips. `known` are open. Of the others Kolom may
    /// know nothing yet: after a start it has seen only the windows on Spaces shown.
    public mutating func dropClosed(known: Set<String>, isOpen: (String) -> Bool) {
        claim(elsewhere.subtracting(known).filter { !isOpen($0) })
    }

    public mutating func reset() { self = SpaceStrips() }

    /// A reconnect can renumber every Space of a display. With the same number of
    /// Spaces and none in common, they are matched by position.
    private mutating func renumber(_ display: String, to now: Shown) {
        guard let old = order[display], !old.isEmpty, old.count == now.ordered.count,
            Set(old).isDisjoint(with: now.ordered)
        else { return }
        let map = Dictionary(uniqueKeysWithValues: zip(old, now.ordered))
        if let s = shown[display], let mapped = map[s] { shown[display] = mapped }
        if let strips = stashed[display] {
            stashed[display] = Dictionary(
                strips.compactMap { key, value in map[key].map { ($0, value) } }, uniquingKeysWith: { a, _ in a })
        }
        order[display] = now.ordered
    }

    /// Strips of Spaces that no longer exist, and empty ones, are let go: their
    /// windows were moved by macOS and will be found where they are.
    private mutating func prune() {
        for (display, strips) in stashed {
            let known = Set(order[display] ?? [])
            let kept = strips.filter { (known.isEmpty || known.contains($0.key)) && !$0.value.windowIDs.isEmpty }
            stashed[display] = kept.isEmpty ? nil : kept
        }
    }
}
