import CoreGraphics

/// Finds windows that opened behind others. macOS puts a window of an app that is not in
/// front directly behind the front window; columns fill the screen, so an alert that opens
/// there cannot be seen at all.
public struct AlertWatch {
    /// An app can take a moment to say what kind of window it opened.
    public static let patience: Double = 4
    /// How long an alert waits for a pause in typing.
    public static let longest: Double = 60
    /// Less than this much of a window hidden leaves enough to notice it by.
    public static let hiddenShare: Double = 0.25
    private var shown: Set<UInt32>?
    private var waiting: [UInt32: (since: Double, isAlert: Bool)] = [:]
    public init() {}
    /// Some window is still to be judged or brought forward.
    public var isWaiting: Bool { !waiting.isEmpty }
    /// Everything on screen counts as known again: another Space came into view, or
    /// Kolom was not looking.
    public mutating func reset() {
        shown = nil
        waiting = [:]
    }
    /// Windows that appeared since the last look and are hidden behind another app's.
    /// `windows` is front to back; `managed` are Kolom's columns, which are no alerts.
    public mutating func hidden(in windows: [ShownWindow], managed: Set<UInt32>, at time: Double) -> [ShownWindow] {
        let numbers = Set(windows.map(\.number))
        defer { shown = numbers }
        guard let shown else { return [] }
        for number in numbers.subtracting(shown) { waiting[number] = (time, false) }
        waiting = waiting.filter { number, entry in
            numbers.contains(number) && !managed.contains(number) && time >= entry.since
                && time - entry.since < (entry.isAlert ? Self.longest : Self.patience)
        }
        return windows.enumerated().filter { index, window in
            waiting[window.number] != nil && Self.isHidden(window, behind: windows[..<index])
        }.map(\.element)
    }
    /// It is an alert, and waits until it can come forward.
    public mutating func confirm(_ number: UInt32) { waiting[number]?.isAlert = true }
    /// Brought forward once, or no alert: it is left where the user puts it from now on.
    public mutating func settle(_ number: UInt32) { waiting[number] = nil }
    public static func isHidden(_ window: ShownWindow, behind front: ArraySlice<ShownWindow>) -> Bool {
        let area = window.frame.width * window.frame.height
        guard area > 0 else { return false }
        return front.contains { other in
            guard other.pid != window.pid else { return false }
            let overlap = other.frame.intersection(window.frame)
            return !overlap.isNull && overlap.width * overlap.height >= area * hiddenShare
        }
    }
}
