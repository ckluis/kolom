import AppKit
import ApplicationServices
import SwiftUI
import KolomCore

struct DisplayModel: Identifiable {
    let id: String
    let name: String
    let frame: CGRect  // AX coordinates, including menu bar and native Dock exclusions.
    let screen: NSScreen?
    var fullFrame: CGRect {
        screen.map {
            accessibilityRect($0.frame, primaryTop: Double(NSScreen.screens.first?.frame.maxY ?? 0))
        } ?? frame
    }
}
final class KolomController: ObservableObject {
    /// Published by hand: every rail redraws on a change, and none shows the scroll
    /// position, or the sizes a drag passes through (the command shelf does).
    var workspaces: [String: Workspace] = [:] {
        willSet {
            let sizesShown = !interacting || commandDisplay != nil
            let same =
                newValue.count == workspaces.count
                && newValue.allSatisfy { id, space in
                    guard let old = workspaces[id] else { return false }
                    return sizesShown ? old.matchesIgnoringOffset(space) : old.matchesIgnoringSizes(space)
                }
            if !same { objectWillChange.send() }
        }
    }
    @Published var windows: [String: NativeWindow] = [:]
    @Published var displays: [DisplayModel] = []
    /// Set again by every scroll event, nearly always to the same display.
    var activeDisplay = "" { willSet { if newValue != activeDisplay { objectWillChange.send() } } }
    @Published var enabled = false
    @Published var demo = true
    @Published var commandDisplay: String?
    @Published var performanceDisplay: String?
    @Published var guideDisplay: String?
    let performanceWidth: Double = 640
    /// The Disk Map, a wide panel beside Performance on the same display.
    @Published var diskMap: DiskMapModel.Target?
    var diskMapShown: Bool { diskMap != nil && performanceDisplay != nil }
    /// Displays showing a full-screen app, and those whose Performance or guide is out of
    /// its way until it leaves full screen or the panel is asked for there.
    var fullScreen: Set<String> = []
    @Published var sidePanelsAway: Set<String> = []
    var performanceShown: Bool { performanceDisplay.map { !sidePanelsAway.contains($0) } ?? false }
    var guideShown: Bool { guideDisplay.map { !sidePanelsAway.contains($0) } ?? false }
    /// The Dock setting the displays were last measured with.
    var dockHid = KolomController.dockHides
    @Published var status = "Demo mode · your desktop is unchanged"
    @Published var permissionGranted = false
    @Published var permissionDetails = ""
    @Published var recoveryAvailable = false
    @Published var dropDisplay: String?
    var chooseApp: ((String) -> Void)?
    var launchTargets: [pid_t: (display: String, expires: Date)] = [:]
    var lastFocusedWindow: String?
    var commandWindow: String? {
        bridge.focusedWindowID(in: windows) ?? lastFocusedWindow.flatMap { windows[$0] == nil ? nil : $0 }
            ?? workspaces[activeDisplay]?.focus
    }
    var displayIntentUntil = Date.distantPast
    @Published var draggedID: String?
    @Published var dropTarget: String?
    @Published var dropPlacement: Placement = .below
    @Published var excludedBundles: Set<String> = []
    var showPalette: (() -> Void)?
    var layoutChanged: (() -> Void)?
    /// How long scroll events waited for Kolom, for the live state.
    var scrollTapReport: (() -> [String: Any])?
    let bridge = AccessibilityBridge()
    var originals: [String: OriginalWindow] = [:]
    var parked: Set<String> = []
    var offStrip: Set<String> = []
    var expected: [String: CGRect] = [:]
    var suspended: [String: NativeWindow] = [:]
    var animation: Timer?
    var displayChangeTask: DispatchWorkItem?
    var displayMemory = DisplayMemory()
    var displayMemoryURL: URL { storage.appendingPathComponent("display-history.json") }
    var timer: Timer?
    var pendingSave: DispatchWorkItem?
    var pendingRefresh: DispatchWorkItem?
    var restoring = false
    var applying = false
    var interacting = false
    var scrollingUntil = Date.distantPast
    /// The strip is scrolling, animating or being resized: each frame is followed by another.
    var inMotion: Bool { interacting || Date() < scrollingUntil }
    var scrollDelta: Double = 0
    var scrollDisplay: String?
    var scrollScheduled = false
    var nativeMouseMonitor: Any?
    var nativeGesture = NativeGesture()
    var geometryFeedback = GeometryFeedback()
    var geometryDiagnostics: [[String: Any]] = []
    var resizeDiagnostics: [[String: Any]] = []
    var agentBusy = false
    /// Changes to the layout that can be taken back; see Controller+History.
    var history = LayoutHistory()
    var recordingChange = false
    /// The strips as a handle's drag began.
    var dragStart: [String: Workspace]?
    var lastGeometryObservation: [String: String] = [:]
    var lastApply = Date.distantPast
    /// The last snapshot written to live-state.json, and when.
    var liveState: [String: Any] = [:]
    var liveStateWritten = Date.distantPast
    /// What restore.json holds, so an unchanged record is not written again.
    var savedRecovery: Data?
    var tokens: [NSObjectProtocol] = []
    let storage: URL
    var stateURL: URL { storage.appendingPathComponent("layout.json") }
    var recoveryURL: URL { storage.appendingPathComponent("restore.json") }
    /// Set in the recovery watchdog: keep records of windows that are on another
    /// Space (it retries on Space changes); the app drops them instead.
    var keepsOtherSpaceRecords = false
    var maxStackMessage = "A column holds at most three windows. Drop between columns to separate them."
    init(storage: URL? = nil) {
        self.storage =
            storage
            ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Kolom")
        try? FileManager.default.createDirectory(at: self.storage, withIntermediateDirectories: true)
        try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: self.storage.path)
        recoveryAvailable = FileManager.default.fileExists(atPath: recoveryURL.path)
        excludedBundles = Set(UserDefaults.standard.stringArray(forKey: "excludedBundles") ?? [])
        permissionGranted = bridge.trusted
        permissionDetails = bridge.permissionReport
        initializePausedWorkspace()
        bridge.onChange = { [weak self] in self?.scheduleRefresh() }
        bridge.onWriteFailed = { [weak self] id, frame in
            guard let self else { return }
            // Not where it was sent: the next layout sends it again.
            if self.expected[id] == frame { self.expected.removeValue(forKey: id) }
            if self.enabled, self.suspension == nil { self.showWriteErrors() }
        }
        bridge.onWriteDelivered = { [weak self] id, frame in
            self?.geometryFeedback.delivered(id, frame: frame, time: Date().timeIntervalSinceReferenceDate)
        }
        nativeMouseMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .leftMouseDragged, .leftMouseUp]) {
            [weak self] event in
            guard let self, self.enabled else { return }
            if event.type == .leftMouseDragged {
                // It is the user's now: do not hold it to a size it was still being given.
                if let window = self.nativeGesture.window { self.bridge.letGo(window) }
            } else if event.type == .leftMouseDown {
                // Where the press was, not where the pointer is by now. Global events
                // carry screen coordinates.
                let top = NSScreen.screens.first?.frame.maxY ?? 0
                let point = CGPoint(x: event.locationInWindow.x, y: top - event.locationInWindow.y)
                // The window the press lands on, focused or not: dragging a background
                // window by its title bar is the usual way to move one, and the press
                // happens before it becomes focused.
                let pressed = self.bridge.windowUnder(point).flatMap { hit -> String? in
                    guard pressStartsWindowGesture(point, frame: hit.frame) else { return nil }
                    return self.windows.first(where: { entry in
                        windowServerNumber(fromID: entry.key, pid: entry.value.pid) == hit.number
                    })?.key
                }
                self.nativeGesture.press(on: pressed.flatMap { self.offStrip.contains($0) ? nil : $0 })
            } else {
                self.nativeGesture.release(at: Date().timeIntervalSinceReferenceDate)
                self.scheduleRefresh()
            }
        }
        let center = NSWorkspace.shared.notificationCenter
        for name in [
            NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification,
            NSWorkspace.didActivateApplicationNotification, NSWorkspace.activeSpaceDidChangeNotification,
        ] {
            tokens.append(
                center.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                    if note.name == NSWorkspace.activeSpaceDidChangeNotification {
                        self?.handleSpaceChange()
                    } else {
                        self?.scheduleRefresh()
                    }
                })
        }
        // System sleep and display sleep are tracked separately: didWake arrives
        // while the displays may still be asleep.
        for (name, flag, value) in [
            (NSWorkspace.willSleepNotification, SessionFlag.systemAsleep, true),
            (NSWorkspace.didWakeNotification, .systemAsleep, false),
            (NSWorkspace.screensDidSleepNotification, .displaysAsleep, true),
            (NSWorkspace.screensDidWakeNotification, .displaysAsleep, false),
            (NSWorkspace.sessionDidResignActiveNotification, .resigned, true),
            (NSWorkspace.sessionDidBecomeActiveNotification, .resigned, false),
        ] {
            tokens.append(
                center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                    self?.handleSession(flag, value)
                })
        }
        // Locking without sleeping posts no workspace notification. These read-only
        // distributed notifications are informational; nothing depends on them existing.
        for (name, locked) in [("com.apple.screenIsLocked", true), ("com.apple.screenIsUnlocked", false)] {
            tokens.append(
                DistributedNotificationCenter.default().addObserver(
                    forName: Notification.Name(name), object: nil, queue: .main
                ) { [weak self] _ in self?.handleSession(.locked, locked) })
        }
        tokens.append(
            NotificationCenter.default.addObserver(
                forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main
            ) { [weak self] _ in
                guard let self else { return }
                self.permissionGranted = self.bridge.checkPermission(force: true)
                self.permissionDetails = self.bridge.permissionReport
            })
        tokens.append(
            NotificationCenter.default.addObserver(
                forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
            ) { [weak self] _ in self?.screensChanged() })
        CGDisplayRegisterReconfigurationCallback(displayReconfigured, Unmanaged.passUnretained(self).toOpaque())
        timer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            guard let self else { return }
            // Assigning a published value redraws every rail, changed or not.
            let trusted = self.bridge.trusted
            if self.permissionGranted != trusted { self.permissionGranted = trusted }
            if self.permissionDetails != self.bridge.permissionReport {
                self.permissionDetails = self.bridge.permissionReport
            }
            if self.healSessionIfActive() { return }
            guard self.enabled else {
                self.writeLiveState()
                return
            }
            // macOS need not report a display change when the Dock starts or stops hiding.
            if self.suspension == nil, self.dockHid != Self.dockHides { self.screensChanged() }
            if trusted, self.suspension == nil, !self.needsFullPass() {
                // Mid-scroll the last snapshot no longer holds; leave it to age.
                if Date() >= self.scrollingUntil { self.touchLiveState() }
                return
            }
            self.refresh()
        }
        // Lets macOS wake the Mac once for several timers.
        timer?.tolerance = 0.15
    }
    var permissionPaneName: String {
        ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 27
            ? "Device Control and Data Access" : "Accessibility"
    }
    /// Why the last pause happened, appended to the final restoration status.
    var pauseReason: String?
    /// Which rule paused and what it saw; logged only, never shown in the status.
    var pauseDetail: String?
    var pauseLogURL: URL { storage.appendingPathComponent("pause-log.json") }
    /// Windows that left a strip, with where they were: one that is listed again goes
    /// back to its stack instead of the end of the strip.
    var departed: [String: (display: String, slot: WindowSlot, time: Date)] = [:]
    /// How long a departed window's place is kept: long enough for a KVM switch to
    /// another computer, a lunch break or a night with the screen locked.
    static let departedMemory: TimeInterval = 12 * 60 * 60
    var windowEventsURL: URL { storage.appendingPathComponent("window-events.json") }
    /// Whether the periodic check must ask every app about its windows, or can stop
    /// at the WindowServer's list, which is much cheaper to read.
    var quietGate = QuietGate()
    /// Alerts that opened behind other windows.
    var alertWatch = AlertWatch()
    var alertsSeen = Date.distantPast
    /// Columns that macOS draws somewhere else than their app reports.
    var drawnWatch = DrawnWatch()
    /// The last pass left a window's size or place undecided: it was skipped, is
    /// settling, or is being retried.
    var geometryUndecided = true
    func needsFullPass() -> Bool {
        let now = Date().timeIntervalSinceReferenceDate
        // Waiting on time alone; nothing on screen need change for these.
        let pending =
            geometryUndecided || !bridge.unresponsivePIDs.isEmpty || !bridge.writeFailures.isEmpty
            || !startupHold.waiting.isEmpty || alertWatch.isWaiting || drawnWatch.isWaiting || absence.isCounting(now: now)
        return quietGate.needsPass(
            bridge.desktopSignature(), at: now, pending: pending, scrolling: Date() < scrollingUntil)
    }
    func scheduleRefresh() {
        guard enabled, !applying else { return }
        pendingRefresh?.cancel()
        let task = DispatchWorkItem { [weak self] in self?.refresh() }
        pendingRefresh = task
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.18, execute: task)
    }
    /// Set while the session is asleep, locked or switched away: Kolom keeps
    /// its layout and records but moves nothing, and resumes by itself.
    /// Unlike a pause, nothing is restored.
    @Published var suspension: SuspensionReason?
    var managing: Bool { enabled && suspension == nil }
    /// Managing and not waiting to judge a Space change: input may move or focus windows.
    var acting: Bool { managing && !spaceChangeDeferred }
    var absence = AbsenceTracker()
    var silence = SilenceTracker()
    /// Apps that stopped answering; a card in their windows' places says so.
    @Published var frozenApps: Set<pid_t> = []
    /// Resumes an app macOS paused. It does nothing to one that is running.
    func wake(_ pid: pid_t) {
        record("wake", ["pid": Int(pid)])
        kill(pid, SIGCONT)
        silence.reset()
        frozenApps.remove(pid)
        layoutChanged?()
        scheduleRefresh()
    }
    /// Windows macOS draws somewhere else than their app reports; a card in their places
    /// offers to open the app anew.
    @Published var stuckWindows: Set<String> = []
    /// Those of them scrolled out of view but still drawn in it, over other windows: where
    /// their card goes, on the window itself.
    var strandedCards: [String: CGRect] = [:]
    /// Asks an app to quit, as from its own menu, and opens it again once it has.
    func reopen(_ pid: pid_t) {
        guard let app = NSRunningApplication(processIdentifier: pid), let url = app.bundleURL else { return }
        record("reopen", ["pid": Int(pid)])
        let name = app.localizedName ?? "The app"
        guard app.terminate() else {
            status = "\(name) did not take the request to quit"
            return
        }
        status = "Waiting for \(name) to quit"
        reopenWhenQuit(app, name: name, url: url, until: Date().addingTimeInterval(60))
    }
    private func reopenWhenQuit(_ app: NSRunningApplication, name: String, url: URL, until end: Date) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            if app.isTerminated {
                NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
                self?.status = "Reopened \(name)"
            } else if Date() < end {
                self?.reopenWhenQuit(app, name: name, url: url, until: end)
            } else {
                self?.status = "\(name) has not quit; it may be asking to save"
            }
        }
    }
    private func noteFrozenApps() {
        let frozen = silence.frozen(silent: bridge.unresponsivePIDs, now: Date().timeIntervalSinceReferenceDate)
        guard frozen != frozenApps else { return }
        record("frozen", ["apps": frozen.compactMap { NSRunningApplication(processIdentifier: $0)?.bundleIdentifier }])
        frozenApps = frozen
        layoutChanged?()
    }
    /// Managed windows kept in the layout although this pass did not list them.
    var absentWindows: Set<String> = []
    /// The temporary display staircase and the pointer routing that keeps crossings on the desk.
    lazy var arrangement = DisplayArrangement(
        read: { Self.displayFrames() },
        // A smoke run may stand beside a working Kolom, whose displays these are.
        write: { SmokeMode.active ? .cannotComplete : Self.configureDisplays($0, $1) }, primary: { CGMainDisplayID() },
        mirrored: { CGDisplayIsInMirrorSet($0) != 0 },
        identify: { CGDisplayCreateUUIDFromDisplayID($0).map { CFUUIDCreateString(nil, $0.takeRetainedValue()) as String } },
        stateURL: storage.appendingPathComponent("display-arrangement.json"),
        sessionID: Self.loginSessionID())
    let pointerRouter = PointerRouter()
    /// Daily check for a newer release on GitHub; reported in live state for agents.
    let updates = UpdateChecker()
    var arrangementTask: DispatchWorkItem?
    /// Keep displays corner to corner while managing, so columns never reach a neighbor.
    var isolateDisplays: Bool {
        get { UserDefaults.standard.object(forKey: "isolateDisplays") as? Bool ?? true }
        set {
            UserDefaults.standard.set(newValue, forKey: "isolateDisplays")
            if newValue { reconcileArrangement() } else if restoreArrangement() { noteDisplayReconfiguration() }
        }
    }
    /// Saved windows kept in place until the first passes after enabling find them.
    var startupHold = StartupHold()
    /// Saved windows the first pass missed, reported once when the hold ends.
    var startupMissed: Set<String>?
    var startupReported = false
    enum SessionFlag { case systemAsleep, displaysAsleep, resigned, locked }
    var inactiveSession: Set<SessionFlag> = []
    /// A Space change arrived inside a display-intent window (Kolom's own
    /// transfers and display changes can post one). Refresh waits until it has
    /// been re-checked.
    var spaceChangeDeferred = false
    /// The strips of Spaces not shown (each display × Space has its own strip).
    var strips = SpaceStrips()
    var stripsURL: URL { storage.appendingPathComponent("space-strips.json") }
    /// Display and Space events with millisecond times, for diagnosing flicker.
    var trace: [[String: Any]] = []
    var traceWrite: DispatchWorkItem?
    /// Until then, refresh and apply are traced too (a display or Space event is recent).
    var traceDetailUntil = Date.distantPast
    /// Records the app dropped because their window was on another Space. When
    /// the user arrives on that Space while Kolom is paused, unreachable ones
    /// are rescued.
    var droppedOtherSpace: [String: OriginalWindow] = [:]
    /// A Space change explained by display reconfiguration that macOS reports just
    /// after it (displays bring their own Spaces) is not the user's.
    var spaceChangeUnexplainedAt: Date?
    var spaceChangeDeferredSince = Date.distantPast
    var lastSpaceChange = Date.distantPast
    var lastDisplayReconfiguration = Date.distantPast
    static func displayFrames() -> [UInt32: CGRect] {
        var count: UInt32 = 0
        guard CGGetActiveDisplayList(0, nil, &count) == .success, count > 0 else { return [:] }
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        guard CGGetActiveDisplayList(count, &ids, &count) == .success else { return [:] }
        return Dictionary(uniqueKeysWithValues: ids.prefix(Int(count)).map { ($0, CGDisplayBounds($0)) })
    }
    static func configureDisplays(_ frames: [UInt32: CGRect], _ scope: CGConfigureOption) -> CGError {
        var config: CGDisplayConfigRef?
        let begin = CGBeginDisplayConfiguration(&config)
        guard begin == .success, let config else { return begin }
        for (id, frame) in frames.sorted(by: { $0.key < $1.key }) {
            guard frame.minX.isFinite, frame.minY.isFinite, abs(frame.minX) < 1e6, abs(frame.minY) < 1e6 else {
                CGCancelDisplayConfiguration(config)
                return .rangeCheck
            }
            let result = CGConfigureDisplayOrigin(config, id, Int32(frame.minX), Int32(frame.minY))
            guard result == .success else {
                CGCancelDisplayConfiguration(config)
                return result
            }
        }
        return CGCompleteDisplayConfiguration(config, scope)
    }
    /// Boot session plus audit session: a stored desk is trusted only within one login.
    static func loginSessionID() -> String? {
        var audit = auditinfo_addr_t()
        guard getaudit_addr(&audit, Int32(MemoryLayout.size(ofValue: audit))) == 0 else { return nil }
        var boot = [UInt8](repeating: 0, count: 128)
        var size = boot.count
        guard sysctlbyname("kern.bootsessionuuid", &boot, &size, nil, 0) == 0, size > 1, size <= boot.count,
            boot[size - 1] == 0
        else { return nil }
        return "\(String(decoding: boot.prefix(size - 1), as: UTF8.self)):\(audit.ai_asid)"
    }
    func refresh(force: Bool = false) {
        // While asleep, locked or switched away, Accessibility and even the
        // permission check can fail transiently; do not treat that as revocation.
        if enabled && suspension == .sessionInactive {
            silence.reset()
            return
        }
        guard enabled, bridge.trusted else {
            if enabled {
                pauseReason = "Accessibility access was removed"
                pause()
            }
            return
        }
        if NSEvent.pressedMouseButtons != 0 || interacting || agentBusy || spaceChangeDeferred { return }
        // Switch strips before listing windows: a Space notification can arrive after
        // a refresh has already seen the new Space's windows.
        syncSpaces()
        quietGate.passed(bridge.desktopSignature(), at: Date().timeIntervalSinceReferenceDate)
        geometryUndecided = true
        // Read before listing windows: busy apps can make that outlast the gesture.
        let gestureWindow = nativeGesture.released(at: Date().timeIntervalSinceReferenceDate)
        var gesturePending = gestureWindow != nil
        let retained = windows
        let wasUnresponsive = bridge.unresponsivePIDs
        let discovered = bridge.discover(retaining: retained, adoptMinimized: true).filter {
            !excludedBundles.contains($0.bundleID)
        }
        if Date() < traceDetailUntil {
            // Windows not where Kolom last put them: macOS (or the user) moved them.
            let moved = discovered.filter { w in
                expected[w.id].map { abs($0.minX - w.frame.minX) > 2 || abs($0.minY - w.frame.minY) > 2 } ?? false
            }.count
            record("refresh", ["listed": discovered.count, "movedSinceKolom": moved])
        }
        // An app that answers again missed the moves skipped while it was busy.
        let recovered = wasUnresponsive.subtracting(bridge.unresponsivePIDs)
        noteFrozenApps()
        // A window is closed when the WindowServer no longer has it. Accessibility alone
        // reported every window closed as the screen locked (2026-11-09 15:28), which
        // dropped them all and lost cmux's home display across a KVM switch.
        let serverWindows = bridge.windowServerNumbers()
        func stillListed(_ window: NativeWindow) -> Bool {
            windowServerNumber(fromID: window.id, pid: window.pid).map(serverWindows.contains) ?? false
        }
        func isOpen(_ window: NativeWindow) -> Bool {
            NSRunningApplication(processIdentifier: window.pid) != nil
                && (bridge.unresponsivePIDs.contains(window.pid) || !bridge.isDestroyed(window.element)
                    || stillListed(window))
        }
        let discoveredIDs = Set(discovered.map(\.id))
        // Where each window is comes from the WindowServer. Accessibility lists some
        // windows while they are on a Space not shown; placing one made macOS switch
        // back to its Space (0.2.16, the LG returned to its first Space within a second).
        var offSpace: Set<String> = []
        // Windows on a Space shown and on others too, such as one assigned to all desktops.
        var shared: [String: Set<UInt64>] = [:]
        if !strips.isEmpty {
            var seen: Set<String> = []
            for w in discovered + Array(retained.values) where w.pid != getpid() && seen.insert(w.id).inserted {
                guard let number = windowServerNumber(fromID: w.id, pid: w.pid),
                    let spaces = Spaces.spaces(ofWindow: number)
                else { continue }
                if spaces.count > 1, discoveredIDs.contains(w.id), spaces.contains(where: strips.isShown) {
                    shared[w.id] = Set(spaces)
                }
                guard strips.wait(w.id, on: spaces) else { continue }
                offSpace.insert(w.id)
                // It left the strip on screen (Mission Control): it is no longer laid out there.
                for key in Array(workspaces.keys) where workspaces[key]?.windowIDs.contains(w.id) == true {
                    workspaces[key]?.remove(w.id)
                }
            }
        }
        // Listed and on a Space shown: such a window leaves any waiting strip.
        strips.claim(discoveredIDs.subtracting(offSpace), alsoOn: shared)
        let waiting = strips.elsewhere.subtracting(shared.keys)
        // Windows missing from this pass keep their column for a grace period,
        // or while in native full screen; closed windows are dropped.
        let previouslyAbsent = absentWindows
        let away = absence.retained(
            previous: Set(retained.keys), discovered: discoveredIDs,
            now: Date().timeIntervalSinceReferenceDate,
            isAlive: { id in retained[id].map(isOpen) ?? false },
            isFullScreen: { [bridge] id in
                // A busy app cannot say, and asking would wait for it; its windows are kept anyway.
                retained[id].map { bridge.unresponsivePIDs.contains($0.pid) || bridge.isFullScreen($0.element) }
                    ?? false
            })
        // A hidden app's windows leave the strip, in view or not, and come back to their places.
        let hiddenApps = Set(NSWorkspace.shared.runningApplications.filter(\.isHidden).map(\.processIdentifier))
        let outOfView = offStrip.filter { id in retained[id].map { !hiddenApps.contains($0.pid) } ?? true }
        let fresh = reconcileRetainedWindows(
            discovered: uniqueByID(discovered, id: \.id), previous: retained,
            hidden: outOfView.union(away).union(waiting).union(
                retained.values.filter { bridge.unresponsivePIDs.contains($0.pid) }.map(\.id)), isAlive: isOpen)
        // Waiting windows that closed leave their strips.
        strips.dropClosed(known: Set(fresh.keys)) { id in
            guard let pid = id.split(separator: ":").first.flatMap({ Int32($0) }),
                NSRunningApplication(processIdentifier: pid) != nil,
                let number = windowServerNumber(fromID: id, pid: pid)
            else { return false }
            return serverWindows.contains(number)
        }
        absentWindows = Set(fresh.keys).subtracting(discoveredIDs)
        for (id, window) in retained where fresh[id] == nil && NSRunningApplication(processIdentifier: window.pid) != nil {
            let reason =
                bridge.isDestroyed(window.element) && !stillListed(window)
                ? "closed (the WindowServer no longer has it)"
                : previouslyAbsent.contains(id)
                    ? "missing from Accessibility past the 10 s grace" : "not listed and not alive"
            logWindowEvent("dropped", id: id, detail: reason)
        }
        // A window that is listed again missed the moves skipped while it was absent.
        let returned = previouslyAbsent.intersection(discoveredIDs)
        let found = discovered + fresh.values.filter { window in !discovered.contains(where: { $0.id == window.id }) }
        let changedMembership = Set(fresh.keys) != Set(windows.keys)
        var changed = force || changedMembership || !returned.isEmpty
        for id in returned { expected.removeValue(forKey: id) }
        // Nor is a window that left the strip where Kolom last put it: showing a hidden app
        // brings its windows back into view.
        for id in retained.keys where fresh[id] == nil { expected.removeValue(forKey: id) }
        for w in retained.values where recovered.contains(w.pid) {
            expected.removeValue(forKey: w.id)
            changed = true
        }
        // While displays reconfigure, macOS moves windows itself (off a display that
        // went away, back onto one that returned) and the display frames here are
        // stale. Taking those moves as drags would forget a window's home display
        // and pull it out of its stack.
        let real = realDisplays()
        let displaysSettled =
            Date() > displayIntentUntil && real.map(\.id) == displays.map(\.id)
            && real.map(\.screen?.frame) == displays.map(\.screen?.frame)
        if !force && Date().timeIntervalSince(lastApply) > 0.4 && Date() > scrollingUntil && displaysSettled {
            gesturePending = false
            geometryUndecided = nativeGesture.released(at: Date().timeIntervalSinceReferenceDate) != nil
            let beforeGesture = gestureWindow == nil ? nil : workspaces
            defer {
                if let gestureWindow, let beforeGesture { noteChange("dragging \(appName(gestureWindow))", from: beforeGesture) }
            }
            var actualWidths: [String: Double] = [:]
            for w in found { actualWidths[w.id] = Double(w.frame.width) }
            // Retained windows of busy apps carry stale frames; they are not readings.
            for w in found
            where w.pid != getpid() && !bridge.unresponsivePIDs.contains(w.pid)
                && !absentWindows.contains(w.id)
            {
                guard let previous = expected[w.id], let display = displayForWindow(w.id) else { continue }
                if offStrip.contains(w.id) {
                    // Out of view, nobody drags it, but macOS can bring it back into view (its
                    // app was shown again, a display changed). Put away once more, then left.
                    guard !bridge.isMoving(w.id), !bridge.isUnfinished(w.id) else { continue }
                    let astray = displays.contains {
                        let shown = $0.fullFrame.intersection(w.frame)
                        return $0.id != display.id && !shown.isNull && shown.width > 12 && shown.height > 12
                    }
                    let decision = geometryFeedback.decision(
                        w.id, actual: w.frame, time: Date().timeIntervalSinceReferenceDate, userGesture: false,
                        astray: astray)
                    if decision == .retry {
                        if astray { recordGeometryObservation(w, requested: previous, decision: decision) }
                        expected.removeValue(forKey: w.id)
                        changed = true
                    }
                    if astray, decision == .retry || decision == .settling { geometryUndecided = true }
                    continue
                }
                // Its newest frame is still on the way, so this reading is from before; or a
                // click came while the app was still taking it. A real drag shows later too.
                // A size it is still animating to is not one it chose, either.
                if bridge.isMoving(w.id) || (gestureWindow != w.id && bridge.isUnfinished(w.id))
                    || (gestureWindow == w.id
                        && geometryFeedback.isSettling(w.id, time: Date().timeIntervalSinceReferenceDate))
                {
                    geometryUndecided = true
                    if gestureWindow == w.id { gesturePending = true }
                    continue
                }
                let resized = abs(w.frame.width - previous.width) > 4 || abs(w.frame.height - previous.height) > 4
                if gestureWindow != w.id {
                    // AX success does not mean the app has finished adopting its size.
                    // Retry once after settling; never turn app constraints into a drag.
                    let room = viewport(display)
                    let decision = geometryFeedback.decision(
                        w.id, actual: w.frame, time: Date().timeIntervalSinceReferenceDate, userGesture: false,
                        astray: w.frame.width > room.width + 4 || w.frame.height > room.height + 4)
                    recordGeometryObservation(w, requested: previous, decision: decision)
                    if decision == .settling || decision == .retry { geometryUndecided = true }
                    switch decision {
                    case .retry:
                        expected.removeValue(forKey: w.id)
                        changed = true
                    case .constrained:
                        if workspaces[display.id]?.accommodateWindowWidth(
                            w.id, actualWidth: w.frame.width, maxWidth: maxColumnWidth(display)) == true
                        {
                            expected.removeValue(forKey: w.id)
                            changed = true
                            if workspaces[display.id]?.focus == w.id {
                                workspaces[display.id]?.reveal(w.id, viewportWidth: viewport(display).width)
                            }
                            status = "Expanded the shared column to fit \(w.appName)’s accepted width"
                        } else if previous.minX >= room.minX - 1, previous.maxX <= room.maxX + 1,
                            // Only wholly in view: at the edge of the screen some apps limit a size
                            // they take elsewhere.
                            workspaces[display.id]?.closeUpColumn(
                                w.id, actualWidths: actualWidths) == true
                        {
                            expected.removeValue(forKey: w.id)
                            changed = true
                            status = "\(w.appName) does not get wider · its column fits it now"
                        } else {
                            status =
                                "\(w.appName) constrained its window geometry · leaving it stable instead of repeating moves"
                        }
                    default: break
                    }
                    continue
                }
                if abs(w.frame.width - previous.width) > 4 {
                    workspaces[display.id]?.setWidth(w.id, w.frame.width)
                    changed = true
                }
                if abs(w.frame.height - previous.height) > 4 {
                    workspaces[display.id]?.setHeight(
                        w.id, height: w.frame.height, availableHeight: viewport(display).height)
                    changed = true
                }
                let moved = abs(w.frame.minX - previous.minX) > 30 || abs(w.frame.minY - previous.minY) > 30
                if resized || moved {
                    expected.removeValue(forKey: w.id)
                    // Until then the app may simply not have reported the drag yet.
                    nativeGesture.finish()
                }
                if moved {
                    let point = CGPoint(x: w.frame.midX, y: w.frame.midY)
                    if let destination = displays.first(where: { $0.frame.contains(point) }),
                        destination.id != display.id
                    {
                        transfer(w.id, to: destination.id, applyNow: false)
                        changed = true
                    } else if resized {
                        continue
                    } else if let target = found.first(where: {
                        $0.id != w.id && !absentWindows.contains($0.id) && displayForWindow($0.id)?.id == display.id
                            && $0.frame.contains(CGPoint(x: w.frame.midX, y: w.frame.minY + 16))
                    }) {
                        let relativeX = (w.frame.midX - target.frame.minX) / max(1, target.frame.width)
                        let edge: Placement =
                            relativeX < 0.2
                            ? .before : relativeX > 0.8 ? .after : w.frame.minY < target.frame.midY ? .above : .below
                        if workspaces[display.id]?.move(w.id, to: target.id, placement: edge) == true { changed = true }
                    } else {
                        let others = found.filter {
                            $0.id != w.id && !absentWindows.contains($0.id) && displayForWindow($0.id)?.id == display.id
                                && !parked.contains($0.id)
                        }
                        if let nearest = others.min(by: {
                            abs($0.frame.midX - w.frame.midX) < abs($1.frame.midX - w.frame.midX)
                        }) {
                            _ = workspaces[display.id]?.move(
                                w.id, to: nearest.id, placement: w.frame.midX < nearest.frame.midX ? .before : .after)
                        }
                        changed = true
                    }
                }
            }
        }
        // This pass could not judge the drag (scrolling, a recent layout): look again
        // rather than let a later pass take it for the app refusing its size.
        if gesturePending { DispatchQueue.main.async { [weak self] in self?.scheduleRefresh() } }
        for (id, w) in windows where w.pid != getpid() && fresh[id] == nil && originals[id] != nil {
            if NSRunningApplication(processIdentifier: w.pid) == nil || (bridge.isDestroyed(w.element) && !stillListed(w)) {
                originals.removeValue(forKey: id)
                suspended.removeValue(forKey: id)
            } else {
                suspended[id] = w
            }
        }
        windows = fresh
        let held = startupHold.held(
            discovered: Set(fresh.keys), now: Date().timeIntervalSinceReferenceDate,
            isRunning: { self.isRunning(windowID: $0) },
            isBusy: { [bridge] id in Int32(id.prefix { $0 != ":" }).map(bridge.unresponsivePIDs.contains) ?? false })
        if fresh.isEmpty, !held.isEmpty {
            record("nothing seen", ["held": held.count, "onScreen": bridge.desktopSignature().windows.count, "access": bridge.trusted])
        }
        noteStartupHold(held)
        geometryFeedback.retain(Set(fresh.keys).union(suspended.keys))
        displayMemory.prune(live: Set(fresh.keys).union(suspended.keys).union(held))
        for w in found where w.pid != getpid() && originals[w.id] == nil {
            originals[w.id] = OriginalWindow(
                id: w.id, pid: w.pid, frame: deskFrame(w.frame), minimized: w.minimized, bundleID: w.bundleID,
                title: w.title)
        }
        // Persist before moving anything. If the record cannot be written, stop
        // moving windows and restore the already-parked ones from memory.
        guard saveRecovery() else {
            pauseReason = status
            pause()
            return
        }
        let allIDs = Set(found.map(\.id)).union(held)
        departed = departed.filter { Date().timeIntervalSince($0.value.time) < Self.departedMemory }
        let previouslyAssigned = Set(workspaces.values.flatMap(\.windowIDs))
        var newlyRevealed: String?
        for d in displays {
            var ids = workspaces[d.id]?.windowIDs.filter { allIDs.contains($0) } ?? []
            let assigned = Set(workspaces.values.flatMap(\.windowIDs))
            // Windows waiting on a Space not shown keep their own strip.
            for w in found where !assigned.contains(w.id) && !waiting.contains(w.id) {
                let target = launchTargets[w.pid].flatMap { $0.expires > Date() ? $0.display : nil }
                // A window coming back belongs on the display it left, if that is still here.
                let home = departed[w.id].flatMap { entry in displays.contains { $0.id == entry.display } ? entry.display : nil }
                let destination =
                    target ?? home
                    ?? (!force && displays.contains(where: { $0.id == activeDisplay }) ? activeDisplay : nil)
                    ?? bestDisplay(for: w.frame)?.id
                if destination == d.id { ids.append(w.id) }
            }
            var space = workspaces[d.id] ?? Workspace()
            let before = space
            space.reconcile(
                ids, defaultWidth: min(640, max(300, viewport(d).width * 0.55)),
                viewportWidth: force ? nil : viewport(d).width)
            let away = departed.filter { $0.value.display == d.id }.sorted { $0.value.time > $1.value.time }
                .map { (id: $0.key, slot: $0.value.slot) }
            for id in before.windowIDs where !space.windowIDs.contains(id) {
                if let slot = before.slot(of: id, away: away) { departed[id] = (d.id, slot, Date()) }
            }
            // Back where they were: not new windows, so the strip does not jump to them.
            let returning = space.windowIDs.filter { !before.windowIDs.contains($0) && departed[$0]?.display == d.id }
            let returnedHere = space.restore(returning.map { (id: $0, slot: departed[$0]!.slot) })
            for id in returning {
                if returnedHere.contains(id), let time = departed[id]?.time {
                    logWindowEvent(
                        "returned", id: id, detail: "back in its place after \(Int(Date().timeIntervalSince(time))) s away")
                }
                departed[id] = nil
            }
            // The widths of a forced pass are being set anew, with their own place to scroll to.
            if !force { space.holdView(from: before) }
            if !force, let opened = ids.last(where: { !previouslyAssigned.contains($0) && !returnedHere.contains($0) }) {
                space.reveal(opened, viewportWidth: viewport(d).width)
                newlyRevealed = opened
                changed = true
                activeDisplay = d.id
            }
            space.clampOffset(viewportWidth: viewport(d).width, desktopTail: true)
            workspaces[d.id] = space
        }
        if newlyRevealed == nil, !bridge.focusPending, Date() > displayIntentUntil,
            let focused = bridge.focusedWindowID(in: windows),
            let d = displayForWindow(focused)
        {
            if Date() > scrollingUntil && workspaces[d.id]?.focus != focused {
                workspaces[d.id]?.reveal(focused, viewportWidth: viewport(d).width)
                changed = true
            }
            lastFocusedWindow = focused
            activeDisplay = d.id
        }
        if changed {
            apply()
            saveLayout()
            if let opened = newlyRevealed, let window = windows[opened] {
                lastFocusedWindow = opened
                bridge.focus(window)
            }
        }
        bringAlertsForward()
        redrawStuckWindows()
        writeLiveState()
    }
    /// A window whose app reports the place Kolom gave it, but which is drawn elsewhere. One
    /// scrolled out of view counts when it is drawn in view, where it covers other windows.
    func redrawStuckWindows() {
        guard enabled, !restoring, NSEvent.pressedMouseButtons == 0, Date() > scrollingUntil, Date() > displayIntentUntil else { return }
        let shown = bridge.desktopSignature().windows
        func near(_ a: CGRect, _ b: CGRect) -> Bool {
            abs(a.minX - b.minX) <= 4 && abs(a.minY - b.minY) <= 4 && abs(a.width - b.width) <= 4 && abs(a.height - b.height) <= 4
        }
        func isInView(_ frame: CGRect) -> Bool {
            displays.contains {
                let part = $0.fullFrame.intersection(frame)
                return !part.isNull && part.width > DrawnWatch.tolerance && part.height > DrawnWatch.tolerance
            }
        }
        let readings = windows.values.compactMap { w -> DrawnWatch.Reading? in
            guard w.pid != getpid(), !absentWindows.contains(w.id),
                !bridge.unresponsivePIDs.contains(w.pid), !bridge.isMoving(w.id), !bridge.isUnfinished(w.id),
                let expected = expected[w.id], abs(expected.minX - w.frame.minX) <= 4, abs(expected.minY - w.frame.minY) <= 4,
                let number = windowServerNumber(fromID: w.id, pid: w.pid),
                let drawn = shown.first(where: { $0.number == number && $0.pid == w.pid }),
                // Two windows of an app can be taken for each other; then one is drawn there.
                !shown.contains(where: { $0.pid == w.pid && $0.number != number && near($0.frame, w.frame) }),
                !offStrip.contains(w.id) || near(drawn.frame, w.frame) || isInView(drawn.frame)
            else { return nil }
            return DrawnWatch.Reading(id: w.id, reported: w.frame, drawn: drawn.frame)
        }
        for id in drawnWatch.toNudge(readings, at: Date().timeIntervalSinceReferenceDate) {
            guard let w = windows[id], let drawn = readings.first(where: { $0.id == id })?.drawn else { continue }
            logWindowEvent("nudged", id: id, detail: "reported at \(w.frame), drawn at \(drawn)")
            bridge.nudge(w.element, of: w.pid, at: w.frame)
        }
        drawnWatch.retain(Set(windows.keys))
        var cards: [String: CGRect] = [:]
        for reading in readings where drawnWatch.stuck.contains(reading.id) && offStrip.contains(reading.id) {
            guard let w = windows[reading.id], let number = windowServerNumber(fromID: w.id, pid: w.pid),
                let index = shown.firstIndex(where: { $0.number == number }),
                let display = displays.first(where: { $0.fullFrame.contains(CGPoint(x: reading.drawn.midX, y: reading.drawn.midY)) })
            else { continue }
            cards[w.id] = strandedCardFrame(reading.drawn, above: shown[..<index].map(\.frame), viewport: viewport(display))
        }
        let cardsMoved = cards != strandedCards
        strandedCards = cards
        if drawnWatch.stuck != stuckWindows {
            for id in drawnWatch.stuck.subtracting(stuckWindows) {
                logWindowEvent("stuck", id: id, detail: "macOS does not draw it where its app reports it")
            }
            stuckWindows = drawnWatch.stuck
            layoutChanged?()
        } else if cardsMoved {
            layoutChanged?()
        }
        // Look again soon rather than at the next periodic check: the user is waiting for it.
        if drawnWatch.isWaiting {
            DispatchQueue.main.asyncAfter(deadline: .now() + DrawnWatch.settling + 0.05) { [weak self] in self?.scheduleRefresh() }
        }
    }
    /// An alert that opened behind the columns comes to the front, once.
    func bringAlertsForward() {
        // Another Space brings its own windows into view, and so does waking up; those did
        // not just open.
        if lastSpaceChange > alertsSeen || Date().timeIntervalSince(alertsSeen) > QuietGate.longest + 5 {
            alertWatch.reset()
        }
        alertsSeen = Date()
        let managed = Set(windows.values.compactMap { windowServerNumber(fromID: $0.id, pid: $0.pid) })
        let hidden = alertWatch.hidden(
            in: bridge.desktopSignature().windows, managed: managed, at: Date().timeIntervalSinceReferenceDate)
        // The next key press would go to the alert.
        let typing = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .keyDown) < 1.5
        for window in hidden {
            bridge.bringForward(window, typing: typing) { [weak self] result in
                switch result {
                case .unknown: break
                case .waiting: self?.alertWatch.confirm(window.number)
                case .notAnAlert, .broughtForward: self?.alertWatch.settle(window.number)
                }
            }
        }
    }
    func apply(reflow: Bool = true) {
        var traceWrites = 0
        let traceStart = Date()
        defer {
            if traceWrites > 0, Date() < traceDetailUntil {
                record("apply", ["writes": traceWrites, "ms": Int(Date().timeIntervalSince(traceStart) * 1000)])
            }
        }
        // Suspended: no moves. Panels still refresh (Performance opens and closes);
        // syncPanels never calls back into apply or focus.
        if suspension != nil {
            layoutChanged?()
            return
        }
        guard enabled, !demo else {
            layoutChanged?()
            return
        }
        applying = true
        offStrip = []
        defer {
            applying = false
            lastApply = Date()
            layoutChanged?()
        }
        for d in displays {
            let area = viewport(d)
            guard var space = workspaces[d.id] else { continue }
            if space.fitColumns(maxWidth: maxColumnWidth(d)) {
                space.clampOffset(viewportWidth: area.width, desktopTail: true)
                workspaces[d.id] = space
                saveLayout()
            }
            let screenRect = d.fullFrame
            let frames = space.frames(in: area)
            for id in space.windowIDs {
                guard let w = windows[id], let virtual = frames[id] else { continue }
                // A busy app cannot take writes; place it once it responds again.
                if bridge.unresponsivePIDs.contains(w.pid) || absentWindows.contains(id) { continue }
                let screenFrames = displays.map(\.fullFrame)
                let crossesForeign = screenFrames.filter { $0 != screenRect }.contains {
                    let i = virtual.intersection($0)
                    return !i.isNull && i.width > 0 && i.height > 0
                }
                let outside = virtual.maxX <= area.minX || virtual.minX >= area.maxX || crossesForeign
                guard
                    let physical = outside
                        ? isolatedParkingFrame(
                            virtual, owner: screenRect, screens: screenFrames, before: virtual.minX < area.minX)
                        : virtual
                else {
                    pauseReason = "a display has no isolated native parking edge"
                    pause()
                    return
                }
                if outside { offStrip.insert(id) }
                if w.minimized || parked.contains(id) {
                    guard bridge.minimize(w, false) else {
                        status = "\(w.appName) refused to restore a minimized window."
                        continue
                    }
                    parked.remove(id)
                    windows[id]?.minimized = false
                }
                // Only send changes. Do not interpret an immediate readback as a
                // minimum size: AX geometry updates in many apps are asynchronous.
                if expected[id] != physical || w.minimized {
                    let resize = expected[id]?.size != physical.size
                    traceWrites += 1
                    // `windows` is not re-read while a handle is dragged; the last frame
                    // sent says where the window is now.
                    var current = w
                    if let last = expected[id] { current.frame = last }
                    bridge.setFrame(current, physical, resize: resize)
                    expected[id] = physical
                    geometryFeedback.recordWrite(id, frame: physical, time: Date().timeIntervalSinceReferenceDate)
                }
            }
        }
        showWriteErrors()
    }
    func showWriteErrors() {
        if let error = bridge.lastError, !bridge.writeFailures.isEmpty {
            status = error
            showingWriteError = true
        } else if showingWriteError, enabled {
            // The refusal resolved; do not leave it on the status line.
            showingWriteError = false
            status = "Managing this Space · pause restores the original window positions"
        }
    }
    var showingWriteError = false
    deinit {
        if let nativeMouseMonitor { NSEvent.removeMonitor(nativeMouseMonitor) }
        CGDisplayRemoveReconfigurationCallback(displayReconfigured, Unmanaged.passUnretained(self).toOpaque())
    }
}
/// Runs on the registering (main) run loop for each display reconfiguration stage, including the
/// begin stage that precedes the Space notifications of a display coming up.
private func displayReconfigured(
    _ display: CGDirectDisplayID, _ flags: CGDisplayChangeSummaryFlags, _ context: UnsafeMutableRawPointer?
) {
    guard let context else { return }
    let controller = Unmanaged<KolomController>.fromOpaque(context).takeUnretainedValue()
    let raw = flags.rawValue
    if Thread.isMainThread {
        controller.recordReconfiguration(display, raw)
        controller.noteDisplayReconfiguration()
    } else {
        DispatchQueue.main.async {
            controller.recordReconfiguration(display, raw)
            controller.noteDisplayReconfiguration()
        }
    }
}
