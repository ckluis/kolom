import AppKit
import ApplicationServices
import KolomCore
import SwiftUI

/// `Kolom --smoke-test <folder>`: the built app opens its panels and drives them
/// the way a person would, then quits on SIGTERM, writing a report and renders to
/// the folder. It never manages windows, registers shortcuts, checks for updates
/// or touches Kolom's real storage; it uses a throwaway folder instead.
enum SmokeMode {
    static let output: URL? = {
        let arguments = CommandLine.arguments
        guard let flag = arguments.firstIndex(of: "--smoke-test") else { return nil }
        let path =
            arguments.indices.contains(flag + 1)
            ? arguments[flag + 1] : NSTemporaryDirectory() + "kolom-smoke-\(getpid())"
        return URL(fileURLWithPath: path, isDirectory: true)
    }()
    static var active: Bool { output != nil }
    /// Kolom's storage for the run, inside the output folder.
    static let storage: URL? = output?.appendingPathComponent("storage", isDirectory: true)
}

final class SmokeTest {
    private struct Step {
        let name: String
        let timeout: TimeInterval
        let action: () -> Void
        let done: () -> Bool
        let check: () -> String?
    }
    private let delegate: AppDelegate
    private let output: URL
    private var steps: [Step] = []
    private var results: [[String: Any]] = []
    private var handlePanel: NSPanel?
    private var smokeApps: [Process] = []
    private var smokeOpened = Date.distantPast
    /// Processor time the strip's own panels took per frame of a scroll.
    private var frameCost: Double?
    private var tree: URL { output.appendingPathComponent("tree", isDirectory: true) }
    private var reading: MacReading?
    /// Each display's desktop picture when the run began; a smoke run must leave them be.
    private var desktops: [String: String] = [:]

    init(delegate: AppDelegate, output: URL) {
        self.delegate = delegate
        self.output = output
    }

    private var model: KolomController { delegate.model }

    func start() {
        desktops = Self.desktopPictures()
        try? FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        makeTree()
        define()
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self.next(0) }
    }

    private func makeTree() {
        let fm = FileManager.default
        try? fm.removeItem(at: tree)
        for (path, size) in [
            ("keep/photo.raw", 3_000_000), ("junk/cache/blob", 4_000_000), ("junk/old.log", 1_500_000),
            ("tool/Cargo.toml", 200), ("tool/target/debug/app", 2_500_000),
        ] {
            let url = tree.appendingPathComponent(path)
            try? fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            fm.createFile(atPath: url.path, contents: Data(repeating: 7, count: size))
        }
    }

    private func define() {
        let monitor = ResourceMonitor.shared
        steps = [
            Step(
                name: "launch", timeout: 10, action: {}, done: { !self.model.displays.isEmpty },
                check: {
                    self.model.enabled ? "window management started in smoke mode" : nil
                }),
            Step(
                name: "performance panel shows grouped processes", timeout: 25,
                action: { self.model.togglePerformance(self.model.displays.first?.id) },
                done: {
                    self.delegate.performancePanel?.isVisible == true && monitor.detailsReady
                        && monitor.nodes.count > 3
                },
                check: {
                    let all = self.flatten(monitor.nodes)
                    guard all.contains(where: { $0.pids.contains(getpid()) || $0.pid == getpid() }) else {
                        return "this process is not in the table"
                    }
                    guard monitor.cpu != nil else { return "no CPU reading" }
                    return self.render(self.delegate.performancePanel, "performance")
                }),
            Step(
                name: "disk map scans a folder", timeout: 25,
                action: {
                    self.model.openDiskMap(.init(path: self.tree.path, name: "smoke tree", startupDisk: false))
                },
                done: { self.delegate.diskMapModel?.root != nil && self.delegate.diskMapPanel?.isVisible == true },
                check: {
                    guard let map = self.delegate.diskMapModel, let root = map.root else { return "no scan" }
                    guard root.size >= 10_000_000 else { return "scan measured \(root.size) bytes" }
                    guard root.child(named: "tool")?.child(named: "target")?.reclaim == .buildOutput else {
                        return "target beside Cargo.toml not recognised as build output"
                    }
                    guard !self.model.viewport(self.model.displays.first!).isEmpty else { return "no viewport" }
                    return self.render(self.delegate.diskMapPanel, "disk-map")
                }),
            Step(
                name: "disk map marks and deletes", timeout: 15,
                action: {
                    guard let map = self.delegate.diskMapModel, let junk = map.root?.child(named: "junk") else { return }
                    map.toggleMark(junk)
                    // Something inside it is selected, and it was visited, as after a look around.
                    if let cache = junk.child(named: "cache"), let root = map.root {
                        map.go(to: cache, select: nil)
                        map.go(to: root, select: cache)
                    }
                    if let root = map.root { map.toggleMark(root) }  // the mapped folder itself is refused
                    map.removeMarked(permanently: true)
                },
                done: {
                    guard let map = self.delegate.diskMapModel else { return false }
                    return map.removing == nil && map.notice != nil
                },
                check: {
                    let fm = FileManager.default
                    guard !fm.fileExists(atPath: self.tree.appendingPathComponent("junk").path) else {
                        return "the marked folder is still there"
                    }
                    guard fm.fileExists(atPath: self.tree.appendingPathComponent("keep/photo.raw").path) else {
                        return "an unmarked file was removed"
                    }
                    guard self.delegate.diskMapModel?.root?.child(named: "junk") == nil else {
                        return "the map still shows the removed folder"
                    }
                    guard self.delegate.diskMapModel?.selection == nil, self.delegate.diskMapModel?.canGoBack == false else {
                        return "something inside the removed folder is still selected or in the history"
                    }
                    return nil
                }),
            Step(
                name: "disk map closes and frees its scan", timeout: 5, action: { self.model.closeDiskMap() },
                done: { self.delegate.diskMapPanel == nil && self.delegate.diskMapModel == nil },
                check: { self.model.diskMapShown ? "still reserved beside Performance" : nil }),
            Step(
                name: "guide opens and closes", timeout: 10, action: { self.model.toggleGuide() },
                done: { self.delegate.guidePanel?.isVisible == true },
                check: {
                    let rendered = self.render(self.delegate.guidePanel, "guide")
                    self.model.toggleGuide()
                    return rendered
                }),
            Step(
                name: "ask bar opens without the microphone and closes", timeout: 10, action: { self.delegate.showAsk() },
                done: { self.delegate.askPanel?.isVisible == true },
                check: {
                    // A smoke run never listens and never asks for the microphone.
                    guard self.delegate.askModel?.voice.active == false else { return "it is listening" }
                    let rendered = self.render(self.delegate.askPanel, "ask")
                    self.delegate.askModel?.dismiss()
                    return self.delegate.askPanel == nil ? rendered : "it stayed open"
                }),
            Step(
                name: "alerts stay in front of the windows Kolom focuses", timeout: 10,
                action: {
                    guard self.model.bridge.trusted else { return }
                    self.open("both") { pid in
                        guard let window = self.smokeWindows(pid).first(where: { !self.model.bridge.isAlert($0) }) else { return }
                        let icon = NSImage(size: NSSize(width: 32, height: 32))
                        self.model.bridge.focus(NativeWindow(
                            id: "smoke", pid: pid, element: window, title: "", appName: "Smoke", bundleID: "", icon: icon,
                            frame: .zero, minimized: false))
                    }
                },
                done: { !self.model.bridge.trusted || self.settled(1.5) }, check: { self.checkAlert(minimum: 2) }),
            Step(
                name: "an alert that opens behind another app comes forward", timeout: 15,
                action: {
                    guard self.model.bridge.trusted else { return }
                    self.open("cover") { _ in
                        self.model.bringAlertsForward()
                        self.open("alert") { _ in
                            print("smoke: before: \(self.smokeOrder())")
                            self.model.bringAlertsForward()
                        }
                    }
                },
                done: { !self.model.bridge.trusted || (self.smokeApps.count == 2 && self.settled(3)) },
                check: { self.checkAlert(minimum: 2) }),
            Step(
                name: "asking why the Mac is slow measures its apps", timeout: 20,
                action: { MacCheckup.read(stopped: []) { self.reading = $0 } }, done: { self.reading != nil },
                check: {
                    guard let reading = self.reading, reading.memory > 0, reading.apps.contains(where: { $0.memory > 1e7 }) else {
                        return "no measurements"
                    }
                    guard reading.apps.contains(where: { $0.processor > 0 }) else { return "no processor use in any app" }
                    let (text, quit) = macAnswer(.memory, reading)
                    if let quit, !AppDelegate.quittableApps().contains(where: { $0.localizedName == quit }) { return "offers \(quit), which is no open app" }
                    // Counts only: app names stay out of the log.
                    print("smoke: measured \(reading.apps.count) apps, answer of \(text.count) characters, offer: \(quit != nil)")
                    return nil
                }),
            Step(
                name: "shortcuts are recorded, refused and switched off", timeout: 5, action: {}, done: { true },
                check: { self.checkShortcuts() }),
            Step(
                name: "resize handle takes clicks on its whole area", timeout: 5,
                action: {
                    guard let area = NSScreen.screens.first?.visibleFrame else { return }
                    let panel = self.delegate.makeHandlePanel()
                    panel.contentView = ResizeHandle()
                    panel.setFrame(
                        NSRect(x: area.maxX - 200, y: area.midY - 150, width: 10, height: 300), display: true)
                    panel.orderFrontRegardless()
                    self.handlePanel = panel
                },
                done: {
                    guard let panel = self.handlePanel else { return false }
                    // The lock screen is over everything, so no window can be found under a point.
                    if Self.screenIsLocked { return true }
                    return (0..<10).allSatisfy { x in
                        stride(from: 5, to: 300, by: 10).allSatisfy { y in
                            NSWindow.windowNumber(
                                at: NSPoint(x: panel.frame.minX + Double(x) + 0.5, y: panel.frame.minY + Double(y)),
                                belowWindowWithWindowNumber: 0) == panel.windowNumber
                        }
                    }
                },
                check: {
                    self.handlePanel?.close()
                    self.handlePanel = nil
                    if Self.screenIsLocked { print("smoke: SKIPPED the resize handle's area, the screen is locked") }
                    return nil
                }),
            Step(
                name: "rails and handles follow a scroll", timeout: 15, action: { self.scrollStrip(frames: 90) },
                done: { self.frameCost != nil }, check: { self.checkStrip() }),
            Step(
                name: "desktop pictures untouched", timeout: 2, action: {}, done: { true },
                check: {
                    let now = Self.desktopPictures()
                    let changed = now.filter { self.desktops[$0.key] != $0.value }.map(\.key)
                    return changed.isEmpty ? nil : "changed on \(changed.count) display(s)"
                }),
        ]
    }

    /// Starts windows of another app and waits until they are up.
    private func open(_ kind: String, then: @escaping (pid_t) -> Void) {
        let process = Process()
        process.executableURL = Bundle.main.executableURL
        process.arguments = ["--smoke-windows", kind]
        guard (try? process.run()) != nil else { return }
        smokeApps.append(process)
        smokeOpened = Date()
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { then(process.processIdentifier) }
    }
    private func settled(_ time: TimeInterval) -> Bool { Date().timeIntervalSince(smokeOpened) > time }
    private func smokeWindows(_ pid: pid_t) -> [AXUIElement] {
        model.bridge.value(AXUIElementCreateApplication(pid), kAXWindowsAttribute) as? [AXUIElement] ?? []
    }
    /// Titles are private to each app without screen recording: the alert is the small one.
    private func smokeOrder() -> [String] {
        let pids = Set(smokeApps.map(\.processIdentifier))
        return model.bridge.desktopSignature().windows.filter { pids.contains($0.pid) }
            .map { $0.frame.width < 500 ? "alert" : "window" }
    }
    private func checkAlert(minimum: Int) -> String? {
        guard model.bridge.trusted else {
            print("smoke: SKIPPED alerts, no window access")
            return nil
        }
        let order = smokeOrder()
        smokeApps.forEach { $0.terminate() }
        smokeApps = []
        guard order.count >= minimum else { return "only \(order) opened" }
        return order.first == "alert" ? nil : "front to back: \(order)"
    }

    /// Presses keys at the guide's recorder. Nothing is saved, and no key reaches another app.
    private func checkShortcuts() -> String? {
        let store = ShortcutStore.shared
        func press(_ code: UInt16, _ characters: String, _ flags: NSEvent.ModifierFlags) {
            guard let event = NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0, context: nil,
                characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code)
            else { return }
            store.pressed(event)
        }
        store.resetAll()
        defer {
            store.stopRecording()
            store.resetAll()
        }
        store.record(.ask, in: nil)
        press(2, "d", [.option])
        guard store.recording == .ask, store.problem?.command == .ask, store.text(.ask) == "⌃⌥Space" else {
            return "a key in use was not refused"
        }
        press(49, " ", [.control, .option, .shift])
        guard store.recording == nil, store.text(.ask) == "⌃⌥⇧Space" else { return "a new key was not taken" }
        store.record(.commands, in: nil)
        press(51, "\u{7F}", [])
        guard store.text(.commands).isEmpty, store.recording == nil else { return "a shortcut was not switched off" }
        store.record(.desktop, in: nil)
        press(53, "\u{1B}", [])
        guard store.text(.desktop) == "⌥D" else { return "esc changed a shortcut" }
        store.record(.arrange, in: nil)
        press(40, "k", [.command])
        let actions = GuideActions(
            requestAccess: {}, checkAccess: {}, start: {}, ask: { _ in }, toggleAgent: {}, record: { _ in },
            agentEnabled: { false }, close: {})
        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 620, height: 1180), styleMask: [.borderless], backing: .buffered,
            defer: false)
        panel.contentView = NSHostingView(rootView: GuideView(model: model, actions: actions, section: .moves))
        defer { panel.close() }
        panel.isReleasedWhenClosed = false
        return render(panel, "guide-moves")
    }
    /// Changes the gaps of the made-up strips: columns keep their share, and the handles
    /// between stacked windows stay in the gap. Nothing is saved.
    private func checkGaps() -> String? {
        let used = StripGap.current
        let widths = model.workspaces.mapValues { $0.columns.map(\.width) }
        defer { model.setGap(used) }
        for gap in StripGap.allCases {
            model.setGap(gap)
            delegate.syncStripPanels()
            for d in model.displays {
                guard let space = model.workspaces[d.id] else { return "no strip" }
                let area = model.viewport(d)
                guard area.minY == d.frame.minY + gap.rawValue else { return "\(gap.name): margin is \(area.minY - d.frame.minY)" }
                let frames = space.frames(in: area)
                let top = Double(NSScreen.screens.first?.frame.maxY ?? 0)
                for column in space.columns {
                    for (upper, lower) in zip(column.tiles, column.tiles.dropFirst()) {
                        guard let a = frames[upper.id], let b = frames[lower.id], abs(b.minY - a.maxY - gap.rawValue) < 0.5
                        else { return "\(gap.name): stacked windows are not \(gap.rawValue) apart" }
                        guard let handle = delegate.resizePanels["height-" + column.id.uuidString + upper.id]?.frame else {
                            continue  // out of view
                        }
                        guard abs(top - handle.midY - (a.maxY + b.minY) / 2) < 1 else {
                            return "\(gap.name): a handle is not in its gap"
                        }
                    }
                }
            }
        }
        model.setGap(used)
        let same = model.workspaces.allSatisfy { id, space in
            zip(space.columns, widths[id] ?? []).allSatisfy { abs($0.width - $1) < 0.01 }
        }
        return same ? nil : "columns did not return to their widths"
    }
    private static var screenIsLocked: Bool {
        (CGSessionCopyCurrentDictionary() as? [String: Any])?["CGSSessionScreenIsLocked"] as? Bool == true
    }
    /// Scrolls made-up strips on every display at 60 frames a second. No window is moved.
    private func scrollStrip(frames: Int) {
        let element = AXUIElementCreateApplication(getpid())
        let icon = NSApp.applicationIconImage ?? NSImage(size: NSSize(width: 32, height: 32))
        for d in model.displays {
            var space = Workspace()
            for c in 0..<6 {
                let ids = (0..<(c == 2 ? 3 : 1)).map { "smoke:\(d.id):\(c):\($0)" }
                for id in ids {
                    model.windows[id] = NativeWindow(
                        id: id, pid: getpid(), element: element, title: "Smoke \(id)", appName: "Smoke",
                        bundleID: "smoke", icon: icon, frame: .zero, minimized: false)
                }
                space.columns.append(Column(width: 420 + Double(c) * 60, tiles: ids.map { Tile($0) }))
            }
            space.focus = space.windowIDs.first
            model.workspaces[d.id] = space
        }
        delegate.syncStripPanels()
        // The first drawing of the rails is not part of a scroll.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) {
            var frame = 0
            let before = Self.processorTime()
            let timer = Timer(timeInterval: 1.0 / 60, repeats: true) { timer in
                frame += 1
                self.model.scrollingUntil = Date().addingTimeInterval(0.8)
                for d in self.model.displays { self.model.workspaces[d.id]?.offset = Double(frame) * 9 }
                self.delegate.syncStripPanels()
                if frame == frames {
                    timer.invalidate()
                    self.frameCost = (Self.processorTime() - before) / Double(frames) * 1000
                }
            }
            RunLoop.main.add(timer, forMode: .common)
        }
    }
    private func checkStrip() -> String? {
        defer {
            (delegate.railPanels.values.map { $0 as NSPanel } + delegate.resizePanels.values).forEach { $0.close() }
            delegate.railPanels = [:]
            delegate.resizePanels = [:]
            for d in model.displays { model.workspaces[d.id] = Workspace() }
            model.windows = model.windows.filter { !$0.key.hasPrefix("smoke:") }
        }
        print("smoke: strip panels took \(String(format: "%.2f", frameCost ?? 0)) ms of processor time per frame")
        let top = NSScreen.screens.first?.frame.maxY ?? 0
        var expected: [NSRect] = []
        for d in model.displays {
            guard delegate.railPanels[d.id]?.isVisible == true else { return "no rail on \(d.name)" }
            guard let space = model.workspaces[d.id] else { return "no strip on \(d.name)" }
            let area = model.viewport(d)
            let frames = space.frames(in: area)
            for column in space.columns {
                if let edge = columnResizeHandleFrame(frames[column.tiles[0].id]!, viewport: area) {
                    expected.append(NSRect(x: edge.minX, y: top - edge.maxY, width: edge.width, height: edge.height))
                }
            }
        }
        let shown = delegate.resizePanels.filter { $0.key.hasPrefix("width-") && $0.value.isVisible }.map(\.value.frame)
        guard shown.count == expected.count else { return "\(shown.count) handles shown, \(expected.count) expected" }
        for frame in expected
        where !shown.contains(where: { abs($0.minX - frame.minX) <= 1 && abs($0.minY - frame.minY) <= 1 }) {
            return "no handle at \(frame)"
        }
        // A handle reused for a moving column still resizes that column.
        guard let d = model.displays.first, let column = model.workspaces[d.id]?.columns.first(where: {
            delegate.resizePanels["width-" + $0.id.uuidString] != nil
        }), let handle = delegate.resizePanels["width-" + column.id.uuidString]?.contentView as? ResizeHandle
        else { return "no handle to try" }
        guard handle.value?() == column.width else { return "the handle reports another width" }
        return checkFullScreen() ?? checkFrozenCards() ?? checkGaps() ?? checkAsk() ?? checkSetups()
    }
    /// A full-screen app has its display to itself; what was there comes back after it.
    private func checkFullScreen() -> String? {
        let rails = delegate.railPanels.count, handles = delegate.resizePanels.count
        guard delegate.railPanels.values.allSatisfy({ $0.collectionBehavior.contains(.fullScreenNone) }) else {
            return "the rail follows apps into full screen"
        }
        model.fullScreen = Set(model.displays.map(\.id))
        model.frozenApps = [getpid()]
        delegate.syncStripPanels()
        let left = delegate.railPanels.count + delegate.resizePanels.count + delegate.frozenPanels.count
        model.fullScreen = []
        model.frozenApps = []
        delegate.syncStripPanels()
        guard left == 0 else { return "\(left) panels over full-screen apps" }
        guard delegate.railPanels.count == rails, delegate.resizePanels.count == handles else {
            return "the rail or handles did not return after full screen"
        }
        return nil
    }
    /// An app that stops answering has a card in each of its places in view, and none after.
    private func checkFrozenCards() -> String? {
        model.frozenApps = [getpid()]
        delegate.syncStripPanels()
        let places = model.displays.reduce(0) { sum, d in
            let area = model.viewport(d)
            return sum + (model.workspaces[d.id]?.frames(in: area).values.filter {
                frozenCardFrame($0, viewport: area) != nil
            }.count ?? 0)
        }
        let shown = delegate.frozenPanels.values.filter(\.isVisible).count
        let failed = render(delegate.frozenPanels.values.first, "frozen-card")
        model.frozenApps = []
        delegate.syncStripPanels()
        guard places > 0, shown == places else { return "\(shown) cards for \(places) frozen windows in view" }
        guard delegate.frozenPanels.isEmpty else { return "a card stayed after the app answered" }
        return failed
    }
    /// What Ask Kolom does with the made-up strip: finds windows by app and moves them.
    private func checkAsk() -> String? {
        guard let d = model.displays.first, let ids = model.workspaces[d.id]?.columns.compactMap({ $0.tiles.first?.id }), ids.count == 6
        else { return "ask: no strip" }
        for (id, name) in zip(ids, ["Safari", "Notes", "Slack", "Mail", "Visual Studio Code", "cmux"]) {
            guard let w = model.windows[id] else { continue }
            model.windows[id] = NativeWindow(
                id: id, pid: w.pid, element: w.element, title: w.title, appName: name, bundleID: w.bundleID, icon: w.icon,
                frame: w.frame, minimized: false)
        }
        func order() -> [String] { model.workspaces[d.id]?.columns.compactMap { model.windows[$0.tiles[0].id]?.appName } ?? [] }
        func ask(_ text: String) -> String {
            guard case .reorder(let app, let place) = writtenRequest(text) else { return "not understood" }
            var said = "no answer"
            delegate.findWindow(app, or: ids[0], waiting: false) { id, problem in
                guard let id else { said = problem; return }
                self.delegate.reorder(id, place, waiting: false) { said = "\($0) \($1)" }
            }
            return said
        }
        for (text, answer, expected) in [
            ("put Mail before Notes", "true Put Mail before Notes", ["Safari", "Mail", "Notes", "Slack", "Visual Studio Code", "cmux"]),
            ("move VS Code to the front", "true Moved Visual Studio Code to the front", ["Visual Studio Code", "Safari", "Mail", "Notes", "Slack", "cmux"]),
            ("move this right", "true Moved Safari right", ["Visual Studio Code", "Mail", "Safari", "Notes", "Slack", "cmux"]),
            ("swap Mail and Commux", "true Swapped Mail and cmux", ["Visual Studio Code", "cmux", "Safari", "Notes", "Slack", "Mail"]),
            ("stack Notes under Safari", "true Put Notes below Safari", ["Visual Studio Code", "cmux", "Safari", "Slack", "Mail"]),
            ("move Mail to the end", "true Mail is already there", ["Visual Studio Code", "cmux", "Safari", "Slack", "Mail"]),
            ("put Photoshop first", "No Photoshop window is in Kolom's columns right now.", ["Visual Studio Code", "cmux", "Safari", "Slack", "Mail"]),
        ] {
            let said = ask(text)
            guard said == answer, order() == expected else { return "ask “\(text)”: \(said) · \(order())" }
        }
        return checkPlans(ids, order)
    }
    /// What the model's plans do: groups, tidying and follow-ups, each undone in one go.
    private func checkPlans(_ ids: [String], _ order: () -> [String]) -> String? {
        let screens = model.displays.map(\.id)
        let desk = delegate.askDesk(screens: screens, names: screens, pointer: 1, source: ids[0])
        guard ids.allSatisfy({ id in desk.windows.contains { $0.id == id } }), Set(desk.labels).count == desk.windows.count else {
            return "plans: the desk does not list every window once"
        }
        for (action, words) in [
            (AskAction.gather([ids[4], ids[0], ids[3]], stacked: false), "side by side"), (.gather([ids[0], ids[3]], stacked: true), "Stacked"),
            (.sizes([ids[0], ids[2]], .share(.third)), "Resized"), (.place([ids[2], ids[3]], first: true), "front"), (.tidy(display: nil), "Tidied"),
        ] {
            let before = model.workspaces
            var said = "no answer"
            delegate.performPlan(action, screens: screens) { said = "\($0) \($1)" }
            guard said.hasPrefix("true "), said.contains(words) else { return "plans: \(said)" }
            guard Set(model.workspaces.values.flatMap(\.windowIDs)) == Set(before.values.flatMap(\.windowIDs)) else { return "plans: windows were lost" }
            if before.allSatisfy({ model.workspaces[$0.key]?.sameLayout(as: $0.value) == true }) { return "plans: nothing changed (\(said))" }
            guard case .done = model.undoLayout(), before.allSatisfy({ model.workspaces[$0.key]?.sameLayout(as: $0.value) == true }) else {
                return "plans: undo did not bring back what was there before \(said)"
            }
        }
        return nil
    }
    /// Undo, saved setups and titles, on the same made-up strips.
    private func checkSetups() -> String? {
        guard let d = model.displays.first, let start = model.workspaces[d.id] else { return "setups: no strip" }
        defer { model.history.reset() }
        func same(_ other: Workspace) -> Bool { model.workspaces[d.id]?.sameLayout(as: other) == true }
        func undo(redo: Bool = false) -> String? {
            if case .done = model.undoLayout(redo: redo) { return nil }
            return "undo was refused"
        }
        // Everything done to the strip so far, one by one, back to the beginning.
        let ids = start.columns.map { $0.tiles[0].id }
        model.history.reset()
        var steps: [Workspace] = [start]
        func did(_ work: () -> Void) {
            work()
            // Some of these have nothing to do in this strip; those are no step to undo.
            if let now = model.workspaces[d.id], !now.sameLayout(as: steps.last!) { steps.append(now) }
        }
        did { model.carry(ids[0], .right) }
        did { model.resizeColumn(ids[1], .share(.half)) }
        did { model.move(ids[3], to: ids[0], placement: .below) }
        did { model.unstack(ids[3]) }
        did {
            model.beginResize()
            for width in [500.0, 520, 543] { model.width(ids[3], width, reveal: false) }
            model.endResize()
        }
        guard steps.count >= 5 else { return "only \(steps.count - 1) changes were made" }
        for step in steps.dropLast().reversed() {
            if let problem = undo() { return problem }
            guard same(step) else { return "undo did not lead one step back" }
        }
        guard case .refused = model.undoLayout() else { return "undo went past the beginning" }
        for step in steps.dropFirst() {
            if let problem = undo(redo: true) { return "again: \(problem)" }
            guard same(step) else { return "redo did not lead one step on" }
        }

        var said = ""
        func note(_ ok: Bool, _ message: String) { said = "\(ok) \(message)" }
        let count = model.displays.reduce(0) { $0 + (model.workspaces[$1.id]?.windowIDs.count ?? 0) }
        delegate.saveSetup("Smoke", done: note)
        guard said.hasPrefix("true Saved “Smoke”: \(count) windows") else { return said }
        let saved = model.workspaces
        model.carry(ids[4], .left)
        model.resizeColumn(ids[0], .share(.third))
        if model.displays.count > 1 { model.transfer(ids[1], to: model.displays[1].id) }
        delegate.showSetup("Smoke", done: note)
        guard said == "true Set up “Smoke”" else { return said }
        guard saved.allSatisfy({ model.workspaces[$0.key]?.sameLayout(as: $0.value) == true }) else { return "the setup is not as it was saved" }
        if let problem = undo() { return "after a setup: \(problem)" }
        guard !same(saved[d.id]!) else { return "undo left the setup" }
        guard case .run(.save("Smoke", true)) = delegate.prepareAsk(.save(name: "smoke")) else { return "a second Smoke would not ask" }
        guard case .run(.setUp("Smoke")) = delegate.prepareAsk(.setUp(name: "smoke")) else { return "smoke is not Smoke" }
        guard case .explain = delegate.prepareAsk(.setUp(name: "Gaming")) else { return "an unknown setup was not explained" }
        let mode = (try? FileManager.default.attributesOfItem(atPath: model.storage.appendingPathComponent("setups.json").path))?[.posixPermissions] as? Int
        guard mode == 0o600 else { return "setups.json is readable by others" }
        guard SetupStore(storage: model.storage, indexed: false).names == ["Smoke"] else { return "the setup was not kept" }
        guard delegate.setups.delete("Smoke"), delegate.setups.names.isEmpty else { return "the setup was not deleted" }

        // Titles: found, ambiguous, and named before closing.
        model.windows[ids[0]]?.title = "Budget 2026"
        model.windows[ids[1]]?.title = "Budget airlines"
        func find(_ words: String, only: Bool = false) -> String {
            var answer = "no answer"
            delegate.findWindow(words, or: nil, waiting: false, only: only) { id, problem in answer = id ?? problem }
            return answer
        }
        guard find("budget 2026") == ids[0] else { return "title: \(find("budget 2026"))" }
        guard find("budget").contains("2 windows fit") else { return "two titles: \(find("budget"))" }
        guard find("budget 2026", only: true).hasPrefix("No ") else { return "closing went by title without asking" }
        guard case .run(.closeTitled(ids[0], "Budget 2026")) = delegate.prepareAsk(.closeWindow(app: "budget 2026")) else {
            return "closing by title does not name the window"
        }
        return nil
    }
    private static func processorTime() -> Double {
        var usage = rusage()
        getrusage(RUSAGE_SELF, &usage)
        func seconds(_ t: timeval) -> Double { Double(t.tv_sec) + Double(t.tv_usec) / 1e6 }
        return seconds(usage.ru_utime) + seconds(usage.ru_stime)
    }

    static func desktopPictures() -> [String: String] {
        Dictionary(
            NSScreen.screens.map { screen in
                (screen.localizedName + "\(screen.frame)", NSWorkspace.shared.desktopImageURL(for: screen)?.path ?? "")
            }, uniquingKeysWith: { a, _ in a })
    }

    private func next(_ index: Int) {
        guard index < steps.count else {
            finish(passed: true)
            return
        }
        let step = steps[index]
        let started = Date()
        step.action()
        func poll() {
            if step.done() {
                let failure = step.check()
                record(step.name, ok: failure == nil, seconds: Date().timeIntervalSince(started), detail: failure)
                if failure != nil {
                    finish(passed: false)
                } else {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { self.next(index + 1) }
                }
            } else if Date().timeIntervalSince(started) > step.timeout {
                record(step.name, ok: false, seconds: step.timeout, detail: "timed out")
                finish(passed: false)
            } else {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { poll() }
            }
        }
        poll()
    }

    private func record(_ name: String, ok: Bool, seconds: TimeInterval, detail: String?) {
        var entry: [String: Any] = ["step": name, "ok": ok, "seconds": (seconds * 100).rounded() / 100]
        if let detail { entry["detail"] = detail }
        results.append(entry)
        print("smoke: \(ok ? "PASS" : "FAIL") \(name)\(detail.map { " · \($0)" } ?? "")")
    }

    /// Writes the report; on success, quits through SIGTERM as the installer does.
    private func finish(passed: Bool) {
        let report: [String: Any] = [
            "passed": passed, "build": BuildInfo.label, "steps": results,
            "displays": model.displays.map { ["id": $0.id, "frame": "\($0.frame)"] },
        ]
        if let data = try? JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys]) {
            try? data.write(to: output.appendingPathComponent("smoke-report.json"))
        }
        guard passed else { exit(1) }
        print("smoke: quitting on SIGTERM")
        kill(getpid(), SIGTERM)
    }

    private func flatten(_ nodes: [ProcessNode]) -> [ProcessNode] {
        nodes.flatMap { [$0] + flatten($0.children) }
    }

    /// Draws a panel to a PNG; a blank or single-colour panel fails.
    private func render(_ window: NSWindow?, _ name: String) -> String? {
        guard let view = window?.contentView, view.bounds.width > 10, view.bounds.height > 10 else {
            return "\(name): no content"
        }
        view.layoutSubtreeIfNeeded()
        guard let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return "\(name): no bitmap" }
        view.cacheDisplay(in: view.bounds, to: bitmap)
        if let png = bitmap.representation(using: .png, properties: [:]) {
            try? png.write(to: output.appendingPathComponent("\(name).png"))
        }
        var colours = Set<UInt32>()
        let stepX = max(1, bitmap.pixelsWide / 60)
        let stepY = max(1, bitmap.pixelsHigh / 60)
        for x in stride(from: 0, to: bitmap.pixelsWide, by: stepX) {
            for y in stride(from: 0, to: bitmap.pixelsHigh, by: stepY) {
                guard let colour = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { continue }
                colours.insert(
                    UInt32(colour.redComponent * 31) << 10 | UInt32(colour.greenComponent * 31) << 5
                        | UInt32(colour.blueComponent * 31))
            }
        }
        return colours.count < 8 ? "\(name): drew only \(colours.count) colours" : nil
    }
}
