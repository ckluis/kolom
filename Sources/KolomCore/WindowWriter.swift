import CoreGraphics
import Foundation

/// Sends window moves and resizes to each app on a queue of its own, so an app that
/// is slow to answer holds up only its own windows, never scrolling or a drag.
/// Only the newest frame of a window waits: an app that takes 40 ms per move skips
/// the steps in between instead of falling behind.
public final class WindowWriter<Target> {
    public enum Step: Equatable { case position(CGPoint), size(CGSize) }
    public enum Outcome: Equatable {
        case done
        /// The app did not answer in time (a page loading, a modal opening): worth another try.
        case busy(Int32)
        case refused(Int32)
    }
    public enum Failure: Equatable { case move(Int32), stagingMove(Int32), resize(Int32), finalPosition(Int32) }
    /// How long the app gets after a staging move, after each later step, between two looks
    /// at a window that is still changing, and before each retry. `patience` bounds the looking.
    public struct Delays {
        public var staging, correction, look, patience, firstRetry, secondRetry: Double
        public init(
            staging: Double = 0.06, correction: Double = 0.2, look: Double = 0.08, patience: Double = 3,
            firstRetry: Double = 0.25, secondRetry: Double = 0.75
        ) {
            self.staging = staging
            self.correction = correction
            self.look = look
            self.patience = patience
            self.firstRetry = firstRetry
            self.secondRetry = secondRetry
        }
    }
    private struct Request {
        var generation: UInt64
        var target: Target
        var app: Int32
        var from: CGRect
        var frame: CGRect
        var resize: Bool
        var screens: [CGRect]
        var retries = 2
    }
    private let lock = NSLock()
    private var queues: [Int32: DispatchQueue] = [:]
    private var generation: UInt64 = 0
    /// The newest request of each window; older ones stop at their next step.
    private var latest: [String: UInt64] = [:]
    private var waiting: [String: Request] = [:]
    /// Windows whose newest request has not reported yet.
    private var open: Set<String> = []
    /// Windows asked for a size that has not been sent: a move that overtakes the
    /// resize must still send it.
    private var sizeOwed: Set<String> = []
    /// Windows asked for a new size that have not been seen to have it. A later move does
    /// not clear this: an app that animates its resize (Safari) stops it at every move.
    private var unsettled: Set<String> = []
    private let delays: Delays
    private let send: (Target, Step) -> Outcome
    private let read: (Target) -> CGRect?
    /// Called on the app's queue, once a request reached its window or failed.
    private let report: (String, CGRect, Failure?) -> Void

    public init(
        delays: Delays = Delays(), send: @escaping (Target, Step) -> Outcome,
        read: @escaping (Target) -> CGRect?, report: @escaping (String, CGRect, Failure?) -> Void
    ) {
        self.delays = delays
        self.send = send
        self.read = read
        self.report = report
    }

    /// `wait` returns only after the first step was sent, behind anything already
    /// being sent to the app (restoring windows needs that).
    public func move(
        _ id: String, app: Int32, target: Target, from: CGRect, to frame: CGRect, resize: Bool, screens: [CGRect],
        wait: Bool = false
    ) {
        lock.lock()
        generation += 1
        var request = Request(
            generation: generation, target: target, app: app, from: from, frame: frame, resize: resize,
            screens: screens)
        if sizeOwed.contains(id) { request.resize = true }
        if request.resize { sizeOwed.insert(id) }
        let queued = waiting[id]
        // The steps skipped were never sent: the window is still where the first began.
        if let queued { request.from = queued.from }
        latest[id] = generation
        waiting[id] = request
        open.insert(id)
        let queue = appQueue(app)
        lock.unlock()
        if wait {
            queue.sync { self.start(id) }
        } else if queued == nil {
            queue.async { self.start(id) }
        }
    }
    /// Other requests to an app (raising a window), in order with its moves.
    public func perform(app: Int32, _ work: @escaping () -> Void) {
        lock.lock()
        let queue = appQueue(app)
        lock.unlock()
        queue.async(execute: work)
    }
    /// The window's newest frame has not reached it yet; what it reports is older.
    public func isOpen(_ id: String) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return open.contains(id)
    }
    /// Something is still to be sent to the window, or to be checked. Restoring waits for
    /// this: stopping earlier would leave a window partway through an app's animation.
    public func isUnfinished(_ id: String) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return open.contains(id) || unsettled.contains(id)
    }
    /// The user has taken hold of the window: its size is theirs now, so stop seeing to it.
    public func letGo(_ id: String) {
        lock.lock()
        if !open.contains(id), unsettled.remove(id) != nil { latest.removeValue(forKey: id) }
        lock.unlock()
    }
    /// Nothing more is sent, except a step an app is being asked for right now.
    public func cancelAll() {
        lock.lock()
        latest.removeAll()
        waiting.removeAll()
        open.removeAll()
        sizeOwed.removeAll()
        unsettled.removeAll()
        lock.unlock()
    }
    /// Forgets the queues of apps that quit.
    public func retain(apps: Set<Int32>) {
        lock.lock()
        queues = queues.filter { apps.contains($0.key) }
        lock.unlock()
    }

    private func appQueue(_ app: Int32) -> DispatchQueue {
        if let queue = queues[app] { return queue }
        let queue = DispatchQueue(label: "Kolom window writes \(app)", qos: .userInteractive)
        queues[app] = queue
        return queue
    }
    private func start(_ id: String) {
        lock.lock()
        let request = waiting.removeValue(forKey: id)
        lock.unlock()
        if let request { run(id, request) }
    }
    private func isCurrent(_ id: String, _ request: Request) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return latest[id] == request.generation
    }
    private func later(_ id: String, _ request: Request, after delay: Double, _ work: @escaping () -> Void) {
        lock.lock()
        let queue = appQueue(request.app)
        lock.unlock()
        queue.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self, self.isCurrent(id, request) else { return }
            work()
        }
    }
    private func finish(_ id: String, _ request: Request, _ failure: Failure?) {
        lock.lock()
        let current = latest[id] == request.generation
        if current {
            open.remove(id)
            if failure != nil {
                sizeOwed.remove(id)
                unsettled.remove(id)
            }
        }
        lock.unlock()
        // A newer request will report for this window.
        if current { report(id, request.frame, failure) }
    }
    private func sizeSent(_ id: String, _ request: Request) {
        lock.lock()
        // A newer request may owe a different size.
        if latest[id] == request.generation { sizeOwed.remove(id) }
        lock.unlock()
    }
    private func retry(_ id: String, _ request: Request) -> Bool {
        guard request.retries > 0 else { return false }
        var next = request
        next.retries -= 1
        later(id, request, after: request.retries == 2 ? delays.firstRetry : delays.secondRetry) { self.run(id, next) }
        return true
    }
    private func run(_ id: String, _ request: Request) {
        let position = Step.position(request.frame.origin)
        guard request.resize else {
            switch send(request.target, position) {
            case .done:
                // This move may have stopped a resize partway; look once the moves end.
                if isUnsettled(id) { settle(id, request) }
                finish(id, request, nil)
            case .busy(let code): if !retry(id, request) { finish(id, request, .move(code)) }
            case .refused(let code): finish(id, request, .move(code))
            }
            return
        }
        // A growing window must have room at its current origin. Otherwise
        // AppKit may constrain the resize before the final position is applied.
        guard resizeNeedsStaging(from: request.from, to: request.frame, screens: request.screens) else {
            sendSize(id, request)
            return
        }
        switch send(request.target, position) {
        case .done:
            // Acceptance does not mean the app has processed the move. Resizing in the
            // same turn can still use the previous grid row's remaining screen height.
            later(id, request, after: delays.staging) { self.sendSize(id, request) }
        case .busy(let code): if !retry(id, request) { finish(id, request, .stagingMove(code)) }
        case .refused(let code): finish(id, request, .stagingMove(code))
        }
    }
    /// Sees a resized window to its frame. Some apps (Safari) animate both moves and
    /// resizes, for longer when they are busy, and each stops the other where it is. So
    /// nothing is sent while the window is still changing; once it is still, it is asked
    /// for what is missing, one thing at a time, a limited number of times.
    private struct Settling {
        var last: CGRect?
        var sizes = 0, moves = 0
        /// Moved wholly onto its screen to be sized there.
        var broughtIn = false
        let end: Date
    }
    private func settle(_ id: String, _ request: Request) {
        let state = Settling(end: Date().addingTimeInterval(delays.patience))
        later(id, request, after: delays.correction) { self.look(id, request, state) }
    }
    private func look(_ id: String, _ request: Request, _ state: Settling) {
        let target = request.frame
        var state = state
        func near(_ a: CGFloat, _ b: CGFloat) -> Bool { abs(a - b) <= 1 }
        guard let now = read(request.target) else {
            // Nothing to go by (the app is not answering): leave it in its place.
            ask(id, request, .position(target.origin))
            settled(id, request)
            return
        }
        let sized = near(now.width, target.width) && near(now.height, target.height)
        let placed = near(now.minX, target.minX) && near(now.minY, target.minY)
        if sized && placed {
            settled(id, request)
            return
        }
        let still = state.last.map {
            abs($0.minX - now.minX) + abs($0.minY - now.minY) + abs($0.width - now.width) + abs($0.height - now.height) < 0.5
        }
        if still != true, Date() < state.end {
            state.last = now
            later(id, request, after: delays.look) { self.look(id, request, state) }
            return
        }
        // Asked for its size again at first, and once more from another place: some apps
        // (Claude, cmux) limit it to what fits between the window and the screen's edge, so a
        // column partly out of view is sized on screen, then put where it belongs. An app that
        // keeps its own size is left so.
        let step: Step
        if !sized, state.sizes == 1, !state.broughtIn, let inside = placeOnScreen(target, screens: request.screens) {
            state.broughtIn = true
            step = .position(inside)
        } else if !sized, state.sizes == 0 || (state.sizes == 1 && (state.moves == 1 || state.broughtIn)) {
            state.sizes += 1
            step = .size(target.size)
        } else if !placed, state.moves < 2 {
            state.moves += 1
            step = .position(target.origin)
        } else {
            settled(id, request)
            return
        }
        guard isCurrent(id, request), ask(id, request, step) else { return }
        state.last = nil
        later(id, request, after: delays.correction) { self.look(id, request, state) }
    }
    /// Returns false when the app would not take it, which ends the settling.
    @discardableResult private func ask(_ id: String, _ request: Request, _ step: Step) -> Bool {
        switch send(request.target, step) {
        case .done: return true
        case .busy(let code), .refused(let code):
            settled(id, request)
            if case .size = step { finish(id, request, .resize(code)) } else { finish(id, request, .finalPosition(code)) }
            return false
        }
    }
    private func isUnsettled(_ id: String) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return unsettled.contains(id)
    }
    private func settled(_ id: String, _ request: Request) {
        lock.lock()
        if latest[id] == request.generation { unsettled.remove(id) }
        lock.unlock()
    }
    private func sendSize(_ id: String, _ request: Request) {
        switch send(request.target, .size(request.frame.size)) {
        case .done:
            sizeSent(id, request)
            lock.lock()
            // Even when a newer move is waiting: that move looks after it.
            if latest[id] != nil { unsettled.insert(id) }
            lock.unlock()
            settle(id, request)
            finish(id, request, nil)
        case .busy(let code): if !retry(id, request) { finish(id, request, .resize(code)) }
        case .refused(let code): finish(id, request, .resize(code))
        }
    }
}
