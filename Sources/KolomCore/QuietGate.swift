import CoreGraphics

/// One ordinary window as the WindowServer shows it, front to back.
public struct ShownWindow: Equatable {
    public var number: UInt32
    public var pid: Int32
    public var frame: CGRect
    public init(number: UInt32, pid: Int32, frame: CGRect) {
        self.number = number
        self.pid = pid
        self.frame = frame
    }
}

/// What is on screen, cheap to read. Opening, closing, moving, resizing, hiding,
/// minimizing, focusing and Space changes all show up in it.
public struct DesktopSignature: Equatable {
    public var windows: [ShownWindow]
    public var frontmost: Int32?
    public init(windows: [ShownWindow], frontmost: Int32?) {
        self.windows = windows
        self.frontmost = frontmost
    }
}

/// Decides whether the periodic check must ask every app about its windows, which
/// blocks for tens of milliseconds, or can stop at "nothing on screen changed".
public struct QuietGate {
    /// A full pass runs at least this often, whatever the screen shows.
    public static let longest: Double = 15
    /// Full passes go on this long after a change: an app can take a moment to list
    /// a window the WindowServer already shows, or to adopt a size.
    public static let settle: Double = 5
    private var signature: DesktopSignature?
    private var changed = 0.0
    private var lastFull = 0.0
    public init() {}
    /// A full pass is starting, having read `signature` first, so that whatever the
    /// pass itself moves counts as a change afterwards.
    public mutating func passed(_ signature: DesktopSignature, at time: Double) {
        if signature != self.signature { changed = time }
        self.signature = signature
        lastFull = time
    }
    /// `pending`: something is waiting on time alone. `scrolling`: a full pass now
    /// would make the strip stutter; it runs once scrolling ends.
    public func needsPass(_ current: DesktopSignature, at time: Double, pending: Bool, scrolling: Bool) -> Bool {
        guard signature != nil, time >= lastFull, time - lastFull < Self.longest else { return true }
        if scrolling { return false }
        return pending || current != signature || time - changed < Self.settle
    }
}
