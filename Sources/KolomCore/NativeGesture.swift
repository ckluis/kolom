import CoreGraphics

/// A press on a window's title bar or edge, kept until the change it made is adopted.
/// macOS reports the new frame only after the release, and a pass can be too early
/// (the app still reports the old frame) or skip the geometry check altogether.
public struct NativeGesture: Equatable {
    /// How long after the release a frame change still counts as the user's.
    public static let memory: Double = 1
    public private(set) var window: String?
    private var until: Double?
    public init() {}
    public mutating func press(on window: String?) {
        self.window = window
        until = nil
    }
    public mutating func release(at time: Double) {
        if window != nil { until = time + Self.memory }
    }
    /// The window whose frame change is the user's at `time`; nil while still pressed.
    public func released(at time: Double) -> String? {
        guard let until, time < until else { return nil }
        return window
    }
    /// The change was adopted: later ones are the app's again.
    public mutating func finish() {
        window = nil
        until = nil
    }
}

/// Whether a press on a window can move or resize it: on or near an edge, or in the
/// title bar. Toolbars with tabs (cmux, Safari) reach well below a plain 36-point title
/// bar. macOS takes edge presses a few points outside the frame too, so the point need
/// not be inside; the caller has asked the WindowServer which window it lands on.
public func pressStartsWindowGesture(_ point: CGPoint, frame: CGRect) -> Bool {
    point.x < frame.minX + 12 || point.x > frame.maxX - 12 || point.y > frame.maxY - 12
        || point.y < frame.minY + min(120, max(36, frame.height * 0.15))
}

/// Whether a resize must move the window first and size it a moment later: it changes
/// display, or grows past its screen's edge from where it is now. A window already at
/// its target gains nothing from the move, and while a handle is dragged each step
/// would cancel the delayed resize of the one before, so it would not follow the pointer.
public func resizeNeedsStaging(from current: CGRect, to target: CGRect, screens: [CGRect]) -> Bool {
    func screen(_ frame: CGRect) -> Int? {
        screens.firstIndex { $0.contains(CGPoint(x: frame.midX, y: frame.midY)) }
    }
    guard abs(current.minX - target.minX) > 1 || abs(current.minY - target.minY) > 1 else { return false }
    let index = screen(current)
    if index != screen(target) { return true }
    guard let index else { return false }
    let bounds = screens[index]
    return (target.height > current.height + 4 && current.minY + target.height > bounds.maxY)
        || (target.width > current.width + 4 && current.minX + target.width > bounds.maxX)
}

/// Where a window of this size stands wholly on its screen, as near as possible to where it
/// is to go; nil when it already does there.
public func placeOnScreen(_ target: CGRect, screens: [CGRect]) -> CGPoint? {
    func overlap(_ screen: CGRect) -> CGFloat {
        let shared = screen.intersection(target)
        return shared.isNull ? 0 : shared.width * shared.height
    }
    func distance(_ screen: CGRect) -> CGFloat {
        max(screen.minX - target.maxX, target.minX - screen.maxX, 0)
            + max(screen.minY - target.maxY, target.minY - screen.maxY, 0)
    }
    guard let screen = screens.max(by: { (overlap($0), -distance($0)) < (overlap($1), -distance($1)) }),
        !screen.insetBy(dx: -1, dy: -1).contains(target)
    else { return nil }
    return CGPoint(
        x: max(screen.minX, min(target.minX, screen.maxX - target.width)),
        y: max(screen.minY, min(target.minY, screen.maxY - target.height)))
}
