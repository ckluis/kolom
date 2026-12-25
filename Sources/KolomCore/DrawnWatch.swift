import CoreGraphics

/// Finds windows that macOS draws somewhere else than their app reports. After macOS had
/// suspended System Settings overnight, it took every move and reported its new place, but
/// stayed drawn past the edge of the screen (2026-12-25): Kolom saw nothing to correct, and
/// its place in the strip was an empty gap.
public struct DrawnWatch {
    public struct Reading: Equatable {
        public var id: String
        public var reported, drawn: CGRect
        public init(id: String, reported: CGRect, drawn: CGRect) {
            self.id = id
            self.reported = reported
            self.drawn = drawn
        }
        var apart: Bool {
            abs(reported.minX - drawn.minX) > DrawnWatch.tolerance || abs(reported.minY - drawn.minY) > DrawnWatch.tolerance
        }
    }
    /// Rounding and shadows never come to this much.
    public static let tolerance: Double = 24
    /// The two are read a moment apart, and a move can fall between them.
    public static let settling: Double = 0.7
    private enum Stage { case noticed, nudged, stuck }
    private var entries: [String: (reading: Reading, since: Double, stage: Stage)] = [:]
    public init() {}
    /// Windows that stayed where they were drawn after a nudge: only their app opening a new
    /// one helps.
    public var stuck: Set<String> { Set(entries.filter { $0.value.stage == .stuck }.keys) }
    /// Some window is still to be judged.
    public var isWaiting: Bool { entries.values.contains { $0.stage != .stuck } }
    /// Windows to move away and back now, once each. `readings` are the windows that can be
    /// judged now, right or wrong; a stuck one out of view stays known.
    public mutating func toNudge(_ readings: [Reading], at time: Double) -> [String] {
        let judged = Set(readings.map(\.id))
        entries = entries.filter { $0.value.stage == .stuck || judged.contains($0.key) }
        var result: [String] = []
        for reading in readings {
            guard reading.apart else {
                entries[reading.id] = nil
                continue
            }
            guard var entry = entries[reading.id], time >= entry.since else {
                entries[reading.id] = (reading, time, .noticed)
                continue
            }
            guard entry.stage != .stuck else { continue }
            if entry.reading != reading {
                // Still moving: judged from here.
                entry.reading = reading
                entry.since = time
            } else if time - entry.since >= Self.settling {
                if entry.stage == .noticed { result.append(reading.id) }
                entry.stage = entry.stage == .noticed ? .nudged : .stuck
                entry.since = time
            }
            entries[reading.id] = entry
        }
        return result
    }
    /// Forgets windows that closed.
    public mutating func retain(_ ids: Set<String>) { entries = entries.filter { ids.contains($0.key) } }
    public mutating func reset() { entries = [:] }
}
