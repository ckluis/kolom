import AppKit
import ApplicationServices
import KolomCore

struct NativeWindow {
    let id: String
    let pid: pid_t
    let element: AXUIElement
    var title: String
    let appName: String
    let bundleID: String
    let icon: NSImage
    var frame: CGRect
    var minimized: Bool
}
struct OriginalWindow: Codable {
    let id: String
    let pid: pid_t
    let frame: CGRect
    let minimized: Bool
    var bundleID: String? = nil
    var title: String? = nil
}
final class AccessibilityBridge {
    var observers: [pid_t: AXObserver] = [:]
    var onChange: (() -> Void)?
    var writeFailures: Set<String> = []
    var lastError: String?
    /// A move or resize was refused, or its app never answered; the frame it was for.
    var onWriteFailed: ((String, CGRect) -> Void)?
    /// A window has been sent its newest frame.
    var onWriteDelivered: ((String, CGRect) -> Void)?
    private var appNames: [String: String] = [:]
    private lazy var writer = WindowWriter<AXUIElement>(
        send: { element, step in
            let status: AXError
            switch step {
            case .position(var point):
                guard let value = AXValueCreate(.cgPoint, &point) else { return .refused(AXError.failure.rawValue) }
                status = AXUIElementSetAttributeValue(element, kAXPositionAttribute as CFString, value)
            case .size(var size):
                guard let value = AXValueCreate(.cgSize, &size) else { return .refused(AXError.failure.rawValue) }
                status = AXUIElementSetAttributeValue(element, kAXSizeAttribute as CFString, value)
            }
            switch status {
            case .success: return .done
            case .cannotComplete: return .busy(status.rawValue)
            default: return .refused(status.rawValue)
            }
        },
        read: { [weak self] in self?.frame($0) },
        report: { [weak self] id, frame, failure in
            DispatchQueue.main.async { self?.noteWrite(id, frame, failure) }
        })
    /// Apps that stopped answering, asked again away from the main thread until they do.
    private var silentPIDs: Set<pid_t> = []
    private var probing: Set<pid_t> = []
    /// Only the newest focus request may bring its app forward.
    private let focusLock = NSLock()
    private var focusRequest = 0
    /// A window was asked to take focus and its app has not answered yet.
    private(set) var focusPending = false
    private var probeDate = Date.distantPast
    private var probeAllowed = false
    private(set) var permissionReport = "Window access has not been checked."
    /// Apps whose window list could not be read during the last discovery pass
    /// (busy, hung or timed out). Their windows are not known to be closed.
    private(set) var unresponsivePIDs: Set<pid_t> = []
    init() {
        // Bound every AX call, including writes to window elements, so one hung
        // app cannot block Kolom's main thread for the system default of ~6 s.
        AXUIElementSetMessagingTimeout(AXUIElementCreateSystemWide(), 0.5)
    }
    var trusted: Bool { checkPermission() }
    @discardableResult func checkPermission(force: Bool = false) -> Bool {
        if AXIsProcessTrusted() {
            probeAllowed = true
            permissionReport = "macOS confirms Kolom can control windows."
            return true
        }
        if !force && Date().timeIntervalSince(probeDate) < 1.5 { return probeAllowed }
        probeDate = Date()
        probeAllowed = false
        var lastStatus: AXError = .apiDisabled
        // Read only: verify another app exposes a controllable standard window.
        // This handles a false-negative preflight; AX still enforces every actual write.
        let candidates = NSWorkspace.shared.runningApplications.filter {
            $0.activationPolicy == .regular && $0.processIdentifier != getpid() && !$0.isHidden
        }
        for app in candidates.prefix(4) {
            let element = AXUIElementCreateApplication(app.processIdentifier)
            AXUIElementSetMessagingTimeout(element, 0.15)
            var raw: CFTypeRef?
            let status = AXUIElementCopyAttributeValue(element, kAXWindowsAttribute as CFString, &raw)
            lastStatus = status
            if status == .apiDisabled { break }
            guard status == .success, let windows = raw as? [AXUIElement] else { continue }
            for window in windows {
                if settable(window, kAXPositionAttribute) && settable(window, kAXSizeAttribute) {
                    probeAllowed = true
                    permissionReport =
                        "Window access verified directly. macOS’s preflight check still reports unavailable."
                    return true
                }
            }
        }
        permissionReport =
            "macOS has not given this running copy window access. AX preflight: false; window probe: \(lastStatus.rawValue)."
        return false
    }
    func requestPermission() {
        _ = AXIsProcessTrustedWithOptions(
            [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary)
        NSWorkspace.shared.open(
            URL(string: "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_Accessibility")!
        )
    }
    func value(_ element: AXUIElement, _ attribute: String) -> CFTypeRef? {
        var result: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &result) == .success else { return nil }
        return result
    }
    func frame(_ element: AXUIElement) -> CGRect? {
        guard let p = value(element, kAXPositionAttribute), let s = value(element, kAXSizeAttribute),
            CFGetTypeID(p) == AXValueGetTypeID(), CFGetTypeID(s) == AXValueGetTypeID()
        else { return nil }
        var point = CGPoint.zero
        var size = CGSize.zero
        guard AXValueGetValue(unsafeBitCast(p, to: AXValue.self), .cgPoint, &point),
            AXValueGetValue(unsafeBitCast(s, to: AXValue.self), .cgSize, &size)
        else { return nil }
        return CGRect(origin: point, size: size)
    }
    func settable(_ element: AXUIElement, _ attribute: String) -> Bool {
        var yes: DarwinBoolean = false
        return AXUIElementIsAttributeSettable(element, attribute as CFString, &yes) == .success && yes.boolValue
    }
    func discover(
        retaining parked: [String: NativeWindow] = [:], includeMinimized: Bool = false, adoptMinimized: Bool = false
    ) -> [NativeWindow] {
        guard trusted else { return [] }
        let cgWindows =
            (CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]])
            ?? []
        var result: [NativeWindow] = []
        var unresponsive = Set<pid_t>()
        defer { unresponsivePIDs = unresponsive }
        var emitted = Set<String>()
        for app in NSWorkspace.shared.runningApplications
        where app.activationPolicy == .regular && app.processIdentifier != getpid() {
            let pid = app.processIdentifier
            // Waiting for a hung app on every pass would stall scrolling each time.
            if !includeMinimized && silentPIDs.contains(pid) {
                unresponsive.insert(pid)
                probe(pid)
                continue
            }
            let ax = AXUIElementCreateApplication(pid)
            AXUIElementSetMessagingTimeout(ax, 0.15)
            var raw: CFTypeRef?
            let status = AXUIElementCopyAttributeValue(ax, kAXWindowsAttribute as CFString, &raw)
            if status == .cannotComplete {
                silentPIDs.insert(pid)
                probe(pid)
            } else {
                silentPIDs.remove(pid)
                // Not before it answers: a registration that times out is never repeated.
                observe(pid, element: ax)
            }
            guard status == .success, let windows = raw as? [AXUIElement] else {
                if status != .noValue && status != .attributeUnsupported { unresponsive.insert(pid) }
                continue
            }
            // Some apps report the same window element more than once.
            var elements: [AXUIElement] = []
            for element in windows where !elements.contains(where: { CFEqual($0, element) }) {
                elements.append(element)
            }
            var accepted: [(element: AXUIElement, rect: CGRect, title: String, minimized: Bool)] = []
            for element in elements {
                guard (value(element, kAXSubroleAttribute) as? String) == kAXStandardWindowSubrole,
                    (value(element, "AXFullScreen") as? Bool) != true,
                    let rect = frame(element), rect.width >= 100, rect.height >= 80,
                    settable(element, kAXPositionAttribute), settable(element, kAXSizeAttribute)
                else { continue }
                let title = (value(element, kAXTitleAttribute) as? String) ?? "Untitled window"
                let minimized = (value(element, kAXMinimizedAttribute) as? Bool) == true
                accepted.append((element, rect, title, minimized))
            }
            let appRows = cgWindows.filter {
                ($0[kCGWindowOwnerPID as String] as? Int32) == pid && ($0[kCGWindowLayer as String] as? Int) == 0
            }
            let rows = appRows.map { row in
                WindowServerRow(
                    number: (row[kCGWindowNumber as String] as? UInt32) ?? 0,
                    frame: (row[kCGWindowBounds as String] as? [String: Any]).flatMap {
                        CGRect(dictionaryRepresentation: $0 as CFDictionary)
                    }, name: row[kCGWindowName as String] as? String)
            }
            let retainedForApp = parked.values.filter { $0.pid == pid }
            let identities = assignWindowIdentities(
                pid: pid,
                candidates: accepted.map { window in
                    WindowIdentityCandidate(
                        frame: window.rect, title: window.title,
                        retainedID: retainedForApp.first { CFEqual($0.element, window.element) }?.id,
                        fallbackKey: String(CFHash(window.element)))
                }, rows: rows, reserved: Set(retainedForApp.map(\.id)))
            for (window, identity) in zip(accepted, identities) where !emitted.contains(identity.id) {
                let id = identity.id
                // Skip windows on other Spaces; retain our own deliberately parked windows.
                let onScreen =
                    identity.row.map { (appRows[$0][kCGWindowIsOnscreen as String] as? Bool) == true } ?? false
                guard
                    includeMinimized || (!app.isHidden && (onScreen || (adoptMinimized && window.minimized)))
                        || parked[id] != nil
                else { continue }
                emitted.insert(id)
                result.append(
                    NativeWindow(
                        id: id, pid: pid, element: window.element,
                        title: window.title.isEmpty ? "Untitled window" : window.title,
                        appName: app.localizedName ?? "App", bundleID: app.bundleIdentifier ?? "",
                        icon: app.icon ?? NSImage(size: NSSize(width: 32, height: 32)), frame: window.rect,
                        minimized: window.minimized))
            }
        }
        let pids = Set(NSWorkspace.shared.runningApplications.map(\.processIdentifier))
        for pid in Array(observers.keys) where !pids.contains(pid) { removeObserver(pid) }
        silentPIDs.formIntersection(pids)
        writer.retain(apps: pids)
        return result
    }
    /// Asks a silent app for its windows on another thread; one question at a time.
    private func probe(_ pid: pid_t) {
        guard probing.insert(pid).inserted else { return }
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let ax = AXUIElementCreateApplication(pid)
            AXUIElementSetMessagingTimeout(ax, 1)
            var raw: CFTypeRef?
            let status = AXUIElementCopyAttributeValue(ax, kAXWindowsAttribute as CFString, &raw)
            DispatchQueue.main.async {
                guard let self else { return }
                self.probing.remove(pid)
                guard status != .cannotComplete, self.silentPIDs.remove(pid) != nil else { return }
                self.onChange?()
            }
        }
    }
    func observe(_ pid: pid_t, element: AXUIElement) {
        guard observers[pid] == nil else { return }
        var observer: AXObserver?
        let callback: AXObserverCallback = { _, _, _, ref in
            guard let ref else { return }
            let bridge = Unmanaged<AccessibilityBridge>.fromOpaque(ref).takeUnretainedValue()
            bridge.onChange?()
        }
        guard AXObserverCreate(pid, callback, &observer) == .success, let observer else { return }
        let ref = Unmanaged.passUnretained(self).toOpaque()
        for name in [
            kAXWindowCreatedNotification, kAXUIElementDestroyedNotification, kAXFocusedWindowChangedNotification,
            kAXWindowMovedNotification, kAXWindowResizedNotification, kAXWindowMiniaturizedNotification,
            kAXWindowDeminiaturizedNotification,
        ] {
            AXObserverAddNotification(observer, element, name as CFString, ref)
        }
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
        observers[pid] = observer
    }
    func removeObserver(_ pid: pid_t) {
        if let observer = observers.removeValue(forKey: pid) {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
        }
    }
    func stopObserving() {
        writer.cancelAll()
        Array(observers.keys).forEach(removeObserver)
    }
    /// Sends a window its frame without waiting for the app; `onWriteFailed` says if it
    /// was refused. `wait` is for restoring windows, where the order of steps matters.
    func setFrame(_ window: NativeWindow, _ frame: CGRect, resize: Bool = true, wait: Bool = false) {
        let top = Double(NSScreen.screens.first?.frame.maxY ?? 0)
        appNames[window.id] = window.appName
        writer.move(
            window.id, app: window.pid, target: window.element, from: window.frame, to: frame, resize: resize,
            screens: NSScreen.screens.map { accessibilityRect($0.frame, primaryTop: top) }, wait: wait)
    }
    /// The window's newest frame has not reached it: what it reports now is older.
    func isMoving(_ id: String) -> Bool { writer.isOpen(id) }
    func letGo(_ id: String) { writer.letGo(id) }
    /// In order with the app's moves, away from the main thread.
    func perform(app: pid_t, _ work: @escaping () -> Void) { writer.perform(app: app, work) }
    /// The window has not been given its last step yet.
    func isUnfinished(_ id: String) -> Bool { writer.isUnfinished(id) }
    private func noteWrite(_ id: String, _ frame: CGRect, _ failure: WindowWriter<AXUIElement>.Failure?) {
        guard let failure else {
            writeFailures.remove(id)
            onWriteDelivered?(id, frame)
            return
        }
        let name = appNames[id] ?? "An app"
        writeFailures.insert(id)
        switch failure {
        case .move(let code): lastError = "\(name) declined a window move (\(code))."
        case .stagingMove(let code): lastError = "\(name) declined its resize staging move (\(code))."
        case .resize(let code): lastError = "\(name) declined a window resize (\(code))."
        case .finalPosition(let code): lastError = "\(name) declined its final window position (\(code))."
        }
        onWriteFailed?(id, frame)
    }
    @discardableResult func minimize(_ w: NativeWindow, _ minimized: Bool) -> Bool {
        AXUIElementSetAttributeValue(
            w.element, kAXMinimizedAttribute as CFString, minimized ? kCFBooleanTrue : kCFBooleanFalse) == .success
    }
    /// Every window the WindowServer has, on every Space, minimized or not. Unlike an
    /// Accessibility element, which can read as invalid for a moment (all at once as
    /// the screen locks), a window is in this list until it is really gone.
    func windowServerNumbers() -> Set<UInt32> {
        let rows = (CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[String: Any]]) ?? []
        return Set(rows.compactMap { $0[kCGWindowNumber as String] as? UInt32 })
    }
    /// What is on screen now, from the WindowServer alone: no app is asked anything.
    func desktopSignature() -> DesktopSignature {
        let rows =
            (CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
                as? [[String: Any]]) ?? []
        let own = getpid()
        return DesktopSignature(
            windows: rows.compactMap { row in
                guard (row[kCGWindowLayer as String] as? Int) == 0,
                    let pid = row[kCGWindowOwnerPID as String] as? Int32, pid != own,
                    let number = row[kCGWindowNumber as String] as? UInt32,
                    let bounds = row[kCGWindowBounds as String] as? NSDictionary,
                    let frame = CGRect(dictionaryRepresentation: bounds)
                else { return nil }
                return ShownWindow(number: number, pid: pid, frame: frame)
            }, frontmost: NSWorkspace.shared.frontmostApplication?.processIdentifier)
    }
    /// The ordinary window a press at a point (Accessibility coordinates, top-left origin)
    /// lands on, focused or not, with its frame. The WindowServer is asked because an edge
    /// takes presses up to about 4 points outside the frame. Kolom's own panels and other
    /// floating windows give nil.
    func windowUnder(_ point: CGPoint) -> (number: UInt32, frame: CGRect)? {
        let top = NSScreen.screens.first?.frame.maxY ?? 0
        let number = NSWindow.windowNumber(
            at: NSPoint(x: point.x, y: top - point.y), belowWindowWithWindowNumber: 0)
        guard number > 0, let id = CGWindowID(exactly: number),
            let row = (CGWindowListCopyWindowInfo([.optionIncludingWindow], id) as? [[String: Any]])?.first,
            (row[kCGWindowLayer as String] as? Int) == 0,
            let bounds = row[kCGWindowBounds as String] as? NSDictionary,
            let frame = CGRect(dictionaryRepresentation: bounds)
        else { return nil }
        return (id, frame)
    }
    func isFullScreen(_ element: AXUIElement) -> Bool { (value(element, "AXFullScreen") as? Bool) == true }
    func isDestroyed(_ element: AXUIElement) -> Bool {
        var value: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, kAXRoleAttribute as CFString, &value) == .invalidUIElement
    }
    /// Behind any moves on their way to the app, so a hung one delays only itself.
    func focus(_ w: NativeWindow) {
        focusLock.lock()
        focusRequest += 1
        let request = focusRequest
        focusLock.unlock()
        focusPending = true
        writer.perform(app: w.pid) { [weak self] in
            guard let self else { return }
            // A slow app must not come forward after another window was chosen.
            func isNewest() -> Bool {
                self.focusLock.lock()
                defer { self.focusLock.unlock() }
                return self.focusRequest == request
            }
            if isNewest() {
                self.minimize(w, false)
                if isNewest() {
                    // Raising the window would cover an alert its app has open.
                    let alerts = self.alerts(of: w.pid).filter { !CFEqual($0, w.element) }
                    NSRunningApplication(processIdentifier: w.pid)?.activate(options: [.activateIgnoringOtherApps])
                    AXUIElementPerformAction(w.element, kAXRaiseAction as CFString)
                    AXUIElementSetAttributeValue(
                        AXUIElementCreateApplication(w.pid), kAXFocusedWindowAttribute as CFString, w.element)
                    for alert in alerts.reversed() { AXUIElementPerformAction(alert, kAXRaiseAction as CFString) }
                }
            }
            DispatchQueue.main.async { if isNewest() { self.focusPending = false } }
        }
    }
    func focusedWindowID(in windows: [String: NativeWindow]) -> String? {
        guard let app = NSWorkspace.shared.frontmostApplication, !silentPIDs.contains(app.processIdentifier) else {
            return nil
        }
        let ax = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(ax, 0.15)
        guard let focused = value(ax, kAXFocusedWindowAttribute), CFGetTypeID(focused) == AXUIElementGetTypeID() else {
            return nil
        }
        return windows.values.first { CFEqual($0.element, focused) }?.id
    }
    func terminalWindowElements() -> [AXUIElement] {
        guard trusted else { return [] }
        return NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.Terminal").flatMap {
            app -> [AXUIElement] in
            let ax = AXUIElementCreateApplication(app.processIdentifier)
            AXUIElementSetMessagingTimeout(ax, 0.3)
            return (value(ax, kAXWindowsAttribute) as? [AXUIElement] ?? []).filter {
                (value($0, kAXSubroleAttribute) as? String) == kAXStandardWindowSubrole
            }
        }
    }
    @discardableResult func requestClose(_ element: AXUIElement) -> Bool {
        guard let button = value(element, kAXCloseButtonAttribute), CFGetTypeID(button) == AXUIElementGetTypeID() else {
            return false
        }
        return AXUIElementPerformAction(unsafeBitCast(button, to: AXUIElement.self), kAXPressAction as CFString)
            == .success
    }
    /// Chooses the app's own menu command for a new window or tab. Returns whether it has one.
    func openNew(_ piece: NewPiece, pid: pid_t) -> Bool {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 1)
        func children(_ element: AXUIElement) -> [AXUIElement] { value(element, kAXChildrenAttribute) as? [AXUIElement] ?? [] }
        guard let bar = value(app, kAXMenuBarAttribute), CFGetTypeID(bar) == AXUIElementGetTypeID() else { return false }
        // The Apple menu is first. The command is in the app's own menu, File or Shell.
        let items = children(unsafeBitCast(bar, to: AXUIElement.self)).dropFirst().prefix(3).flatMap { children($0).flatMap(children) }
        let menu = items.map { item in
            let key = value(item, kAXMenuItemCmdCharAttribute) as? String ?? ""
            return MenuCommand(
                title: value(item, kAXTitleAttribute) as? String ?? "", key: key,
                plain: !key.isEmpty && (value(item, kAXMenuItemCmdModifiersAttribute) as? Int) == 0)
        }
        let english = Locale.preferredLanguages.first?.hasPrefix("en") ?? true
        guard let found = newCommand(piece, in: menu, english: english) else { return false }
        return AXUIElementPerformAction(items[found], kAXPressAction as CFString) == .success
    }
    func close(_ w: NativeWindow) {
        guard let button = value(w.element, kAXCloseButtonAttribute), CFGetTypeID(button) == AXUIElementGetTypeID()
        else { return }
        AXUIElementPerformAction(unsafeBitCast(button, to: AXUIElement.self), kAXPressAction as CFString)
    }
}
