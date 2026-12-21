import AppKit
import CoreGraphics

/// Observe only horizontal/modified scrolling; ordinary vertical scrolling stays
/// with the application. No keystrokes or text are captured or stored.
/// The tap runs on a thread of its own: macOS holds every scroll on the Mac until it
/// answers, so a busy main thread must not be what it waits for.
final class StripInput {
    private let lock = NSLock()
    private var tap: CFMachPort?
    private var loop: CFRunLoop?
    /// Asked on the main thread, only for scrolling that could be the strip's.
    var consume: ((CGPoint, Double, Double) -> Bool)?
    var onUnavailable: (() -> Void)?
    /// The last answer, for the rest of a gesture the main thread is late for. Tap thread only.
    private var lastAnswer = (consumed: false, time: Date.distantPast)
    private static let patience = 0.05
    private var events = 0
    private var slowest: Double = 0
    /// Scrolls seen since the start, and the longest one waited here, in milliseconds.
    var report: [String: Any] {
        lock.lock()
        defer { lock.unlock() }
        return ["events": events, "slowestMs": (slowest * 10).rounded() / 10]
    }
    func start() {
        lock.lock()
        defer { lock.unlock() }
        guard tap == nil else { return }
        let mask = CGEventMask(1 << CGEventType.scrollWheel.rawValue)
        let created = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap, eventsOfInterest: mask,
            callback: { _, type, event, ref in
                guard let ref else { return Unmanaged.passUnretained(event) }
                let input = Unmanaged<StripInput>.fromOpaque(ref).takeUnretainedValue()
                if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                    input.lock.lock()
                    if let tap = input.tap { CGEvent.tapEnable(tap: tap, enable: true) }
                    input.lock.unlock()
                    return Unmanaged.passUnretained(event)
                }
                let start = DispatchTime.now().uptimeNanoseconds
                let taken = input.takes(event)
                let waited = Double(DispatchTime.now().uptimeNanoseconds - start) / 1e6
                input.lock.lock()
                input.events += 1
                input.slowest = max(input.slowest, waited)
                input.lock.unlock()
                return taken ? nil : Unmanaged.passUnretained(event)
            }, userInfo: Unmanaged.passUnretained(self).toOpaque())
        guard let created, let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, created, 0) else {
            onUnavailable?()
            return
        }
        tap = created
        let ready = DispatchSemaphore(value: 0)
        let thread = Thread { [weak self] in
            self?.loop = CFRunLoopGetCurrent()
            CFRunLoopAddSource(CFRunLoopGetCurrent(), source, .commonModes)
            CGEvent.tapEnable(tap: created, enable: true)
            ready.signal()
            CFRunLoopRun()
        }
        thread.name = "Kolom scroll tap"
        thread.qualityOfService = .userInteractive
        thread.start()
        ready.wait()
    }
    private func takes(_ event: CGEvent) -> Bool {
        let continuous = event.getIntegerValueField(.scrollWheelEventIsContinuous) != 0
        let scale: Double = continuous ? 1 : 20
        let dx =
            event.getDoubleValueField(continuous ? .scrollWheelEventPointDeltaAxis2 : .scrollWheelEventDeltaAxis2)
            * scale
        let dy =
            event.getDoubleValueField(continuous ? .scrollWheelEventPointDeltaAxis1 : .scrollWheelEventDeltaAxis1)
            * scale
        let modifier = event.flags.contains(.maskAlternate) || event.flags.contains(.maskShift)
        guard modifier ? abs(dx) + abs(dy) > 0 : abs(dx) > abs(dy) * 1.15 && abs(dx) > 0.1 else { return false }
        let point = event.location
        let question = ScrollQuestion()
        DispatchQueue.main.async { [weak self] in
            question.answer { self?.consume?(point, dx, dy) == true }
        }
        let now = Date()
        // Late: carry on as the gesture began, and leave the main thread nothing to act on
        // unless the app is not getting the event either.
        let consumed = question.wait(
            Self.patience, otherwise: now.timeIntervalSince(lastAnswer.time) < 0.3 && lastAnswer.consumed)
        lastAnswer = (consumed, Date())
        return consumed
    }
    func stop() {
        lock.lock()
        defer { lock.unlock() }
        if let tap {
            CGEvent.tapEnable(tap: tap, enable: false)
            CFMachPortInvalidate(tap)
        }
        if let loop { CFRunLoopStop(loop) }
        tap = nil
        loop = nil
    }
    deinit { stop() }
}

/// One scroll event the main thread is asked about, by a tap thread that waits only briefly.
private final class ScrollQuestion {
    private let lock = NSLock()
    private let answered = DispatchSemaphore(value: 0)
    private var consumed: Bool?
    /// The tap gave up waiting and let the app have the event.
    private var passedOn = false
    func answer(_ ask: () -> Bool) {
        lock.lock()
        let skip = passedOn
        lock.unlock()
        guard !skip else { return }
        let result = ask()
        lock.lock()
        consumed = result
        lock.unlock()
        answered.signal()
    }
    func wait(_ seconds: Double, otherwise: Bool) -> Bool {
        if answered.wait(timeout: .now() + seconds) == .success { return consumed ?? false }
        lock.lock()
        defer { lock.unlock() }
        if let consumed { return consumed }
        passedOn = !otherwise
        return otherwise
    }
}

final class ResizeHandle: NSView {
    var began: (() -> Void)?
    var changed: ((Double) -> Void)?
    var ended: (() -> Void)?
    var vertical = false
    /// The display and window the closures here act on.
    var subject = ""
    var sample: ((String, Double, Double) -> Void)?
    private(set) var isDragging = false
    private var origin = NSPoint.zero
    var value: (() -> Double)?
    private var startingValue: Double = 0
    private var lastDelta: Double = 0
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    /// Kolom is not the active app, so its cursor may not show: the grip lights up too.
    private var hovering = false { didSet { if hovering != oldValue { needsDisplay = true } } }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(
            NSTrackingArea(
                rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }
    override func mouseEntered(with event: NSEvent) { hovering = true }
    override func mouseExited(with event: NSEvent) { hovering = false }
    override func resetCursorRects() { addCursorRect(bounds, cursor: vertical ? .resizeUpDown : .resizeLeftRight) }
    private func screenPoint(_ event: NSEvent) -> NSPoint {
        event.window?.convertPoint(toScreen: event.locationInWindow) ?? origin
    }
    override func mouseDown(with event: NSEvent) {
        origin = screenPoint(event)
        startingValue = value?() ?? 0
        lastDelta = 0
        isDragging = true
        began?()
        sample?("began", startingValue, 0)
    }
    private func update(_ event: NSEvent, phase: String) {
        guard isDragging else { return }
        let p = screenPoint(event)
        let delta = vertical ? origin.y - p.y : p.x - origin.x
        lastDelta = delta
        changed?(startingValue + delta)
        sample?(phase, startingValue, delta)
    }
    override func mouseDragged(with event: NSEvent) { update(event, phase: "dragged") }
    override func mouseUp(with event: NSEvent) {
        // The handle itself has moved with the edge. Mouse-up commits the last
        // drag value rather than recalculating movement in its new coordinates.
        guard isDragging else { return }
        sample?("ended", startingValue, lastDelta)
        isDragging = false
        ended?()
    }
    override func accessibilityValue() -> Any? { value?() }
    override func isAccessibilitySelectorAllowed(_ selector: Selector) -> Bool {
        if selector == #selector(setAccessibilityValue(_:)) { return true }
        return super.isAccessibilitySelectorAllowed(selector)
    }
    override func setAccessibilityValue(_ value: Any?) {
        guard let number = value as? NSNumber, number.doubleValue.isFinite else { return }
        began?()
        changed?(number.doubleValue)
        ended?()
    }
    override func draw(_ dirtyRect: NSRect) {
        NSColor(calibratedRed: 0.37, green: 0.50, blue: 0.29, alpha: hovering ? 1 : 0.60).setFill()
        let half: CGFloat = hovering ? 2 : 1
        let rect =
            vertical
            ? NSRect(x: bounds.midX - 24, y: bounds.midY - half, width: 48, height: half * 2)
            : NSRect(x: bounds.midX - half, y: bounds.midY - 24, width: half * 2, height: 48)
        NSBezierPath(roundedRect: rect, xRadius: half, yRadius: half).fill()
    }
}
