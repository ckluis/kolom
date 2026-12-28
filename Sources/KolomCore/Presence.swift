import Foundation

/// Why window management is suspended. Suspension stops moving windows and
/// keeps the layout and recovery records; unlike a pause, it restores nothing,
/// and management resumes on its own when the reason ends. Only explicit
/// session signals suspend; a Space switch pauses and resumes on return.
public enum SuspensionReason: String, Codable {
    /// Sleep, screen lock, display sleep or fast user switching.
    case sessionInactive
}

/// Decides which managed windows missing from a discovery pass keep their place.
/// A missing window keeps its column while its app runs and its element is
/// valid: for as long as it is in native full screen, otherwise for `grace`
/// seconds (a transient Accessibility gap).
/// Closed windows are never kept, so they cannot come back.
public struct AbsenceTracker {
    public private(set) var missingSince: [String: Double] = [:]
    public static let grace: Double = 10
    public init() {}
    /// A missing window's grace is still running, or ended too recently for a pass to
    /// have acted on it.
    public func isCounting(now: Double) -> Bool {
        missingSince.values.contains { now - $0 < Self.grace + 3 }
    }
    public mutating func retained(
        previous: Set<String>, discovered: Set<String>, now: Double, grace: Double = AbsenceTracker.grace,
        isAlive: (String) -> Bool, isFullScreen: (String) -> Bool
    ) -> Set<String> {
        var kept = Set<String>()
        for id in previous.subtracting(discovered) {
            guard isAlive(id) else {
                missingSince.removeValue(forKey: id)
                continue
            }
            let since = missingSince[id] ?? now
            missingSince[id] = since
            if isFullScreen(id) || now - since < grace { kept.insert(id) }
        }
        for id in Array(missingSince.keys) where discovered.contains(id) || !previous.contains(id) {
            missingSince.removeValue(forKey: id)
        }
        return kept
    }
}

/// Apps that have not answered for a while. macOS pauses apps when memory runs out
/// (2026-12-22: cmux and Safari); their windows cannot be moved, and their columns look
/// empty. A short wait is ordinary and is not reported.
public struct SilenceTracker {
    public static let patience: Double = 10
    private var since: [Int32: Double] = [:]
    public init() {}
    public mutating func frozen(silent: Set<Int32>, now: Double) -> Set<Int32> {
        since = since.filter { silent.contains($0.key) }
        for pid in silent where since[pid] == nil { since[pid] = now }
        return Set(since.filter { now - $0.value >= Self.patience }.keys)
    }
    /// Time asleep or locked says nothing about an app.
    public mutating func reset() { since = [:] }
}

/// The middle of the part of a window's place that is in view, if a card fits there.
public func frozenCardFrame(_ window: CGRect, viewport: CGRect) -> CGRect? {
    let shown = window.intersection(viewport)
    let size = CGSize(width: 320, height: 176)
    guard !shown.isNull, shown.width >= size.width, shown.height >= size.height else { return nil }
    return CGRect(
        x: (shown.midX - size.width / 2).rounded(), y: (shown.midY - size.height / 2).rounded(), width: size.width,
        height: size.height)
}

/// Where that card goes on a window scrolled out of view that macOS still draws in view: over
/// the window itself, unless another window (`above`, those in front of it) is there already.
public func strandedCardFrame(_ drawn: CGRect, above: [CGRect], viewport: CGRect) -> CGRect? {
    guard let card = frozenCardFrame(drawn, viewport: viewport), !above.contains(where: { $0.intersects(card) }) else { return nil }
    return card
}

/// Windows from the saved layout keep their place while Kolom starts. The first
/// passes can miss windows (apps slow to answer a new process, often right after
/// an update), and a window found later would otherwise join the end of the strip.
/// A saved window is held until it is found, its app quits, or `until` passes;
/// a busy app's windows stay held while it does not answer.
public struct StartupHold {
    public private(set) var waiting: Set<String>
    /// Saved windows let go without being found.
    public private(set) var dropped: Set<String> = []
    public private(set) var until: Double
    /// After a time with no windows to be seen at all, how long the rest get to follow.
    public static let afterBlank: Double = 5
    public init(_ saved: Set<String> = [], until: Double = 0) {
        waiting = saved
        self.until = until
    }
    public mutating func held(
        discovered: Set<String>, now: Double, isRunning: (String) -> Bool, isBusy: (String) -> Bool
    ) -> Set<String> {
        let missing = waiting.subtracting(discovered)
        // Not one window of any app: this says nothing about the saved ones.
        if discovered.isEmpty { until = max(until, now + Self.afterBlank) }
        waiting = missing.filter { isRunning($0) && (now < until || isBusy($0)) }
        dropped.formUnion(missing.subtracting(waiting))
        return waiting
    }
}

/// Windows Kolom parked off its strip, or that are briefly missing, can vanish
/// from enumeration. Keep still-existing ones; never retain closed windows.
public func reconcileRetainedWindows<T>(
    discovered: [String: T], previous: [String: T], hidden: Set<String>, isAlive: (T) -> Bool
) -> [String: T] {
    var result = discovered
    for id in hidden where result[id] == nil {
        if let window = previous[id], isAlive(window) { result[id] = window }
    }
    return result
}
