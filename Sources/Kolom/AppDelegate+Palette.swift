import AppKit
import ApplicationServices
import Combine
import SwiftUI
import KolomCore

/// The move palette and Ask Kolom.
extension AppDelegate {
    func chooseApp(on displayID: String) {
        guard model.managing else { return }
        let panel = NSOpenPanel()
        panel.title = "Open an app on this display"
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.begin { [weak self] response in
            guard response == .OK, let self, let url = panel.url else { return }
            self.launchApp(url, on: displayID, moving: true) { _ in }
        }
    }
    /// Opens an app with its new windows going to a display, or shows the window it
    /// already has there. `moving` brings such a window over from another display.
    /// Calls back with what went wrong, if anything.
    func launchApp(_ url: URL, on displayID: String, moving: Bool, done: @escaping (String?) -> Void) {
        model.activeDisplay = displayID
        model.displayIntentUntil = max(model.displayIntentUntil, Date().addingTimeInterval(3))
        let config = NSWorkspace.OpenConfiguration()
        config.activates = false
        NSWorkspace.shared.openApplication(at: url, configuration: config) { app, error in
            DispatchQueue.main.async {
                // Kolom may have paused or suspended while the app was opening.
                guard self.model.managing else { return done("Kolom was paused") }
                guard let app else {
                    let reason = error?.localizedDescription ?? "unknown error"
                    self.model.status = "Could not open app: \(reason)"
                    return done(reason)
                }
                self.model.launchTargets[app.processIdentifier] = (displayID, Date().addingTimeInterval(20))
                // Existing apps may reuse a window rather than create a new one.
                if let existing = self.model.windows.values.first(where: { $0.pid == app.processIdentifier }) {
                    if moving { self.model.transfer(existing.id, to: displayID) }
                    self.model.focus(existing.id)
                }
                self.model.scheduleRefresh()
                done(nil)
            }
        }
    }
    /// Apps where macOS and people keep them, by the name Finder shows.
    static func installedApps() -> [String: URL] {
        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser.appendingPathComponent("Applications").path
        var apps: [String: URL] = [:]
        func add(_ url: URL) {
            let name = url.deletingPathExtension().lastPathComponent
            if apps[name] == nil { apps[name] = url }
        }
        // Running apps first: the copy in use wins over another with its name.
        for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular {
            if let url = app.bundleURL, url.pathExtension == "app" { add(url) }
        }
        for folder in ["/Applications", home, "/System/Applications", "/System/Library/CoreServices/Applications"] {
            let root = URL(fileURLWithPath: folder)
            for item in (try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: [.isDirectoryKey])) ?? [] {
                if item.pathExtension == "app" {
                    add(item)
                } else if (try? item.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true {
                    // One level down: Utilities, and suites in a folder of their own.
                    for inner in (try? fm.contentsOfDirectory(at: item, includingPropertiesForKeys: nil)) ?? []
                    where inner.pathExtension == "app" { add(inner) }
                }
            }
        }
        // Finder lives elsewhere.
        add(URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app"))
        return apps
    }
    /// Opens each app in turn and reports once all have answered.
    func openApps(_ names: [String], on display: DisplayModel?, done: @escaping (Bool, String) -> Void) {
        let installed = Self.installedApps()
        var found: [String] = [], missing: [String] = []
        for name in names {
            if let app = matchApp(name, in: Array(installed.keys)) {
                if !found.contains(app) { found.append(app) }
            } else {
                missing.append(name)
            }
        }
        guard let target = display?.id ?? model.pointerDisplay()?.id ?? model.displays.first?.id else {
            return done(false, "There is no screen to open apps on.")
        }
        var opened: [String] = [], failed: [String] = []
        func report() {
            var parts: [String] = []
            if !opened.isEmpty { parts.append("Opened \(opened.formatted(.list(type: .and)))") }
            if !failed.isEmpty { parts.append("Could not open \(failed.formatted(.list(type: .and)))") }
            if !missing.isEmpty { parts.append("Found no app called \(missing.map { "“\($0)”" }.formatted(.list(type: .or)))") }
            done(failed.isEmpty && missing.isEmpty, parts.joined(separator: ". "))
        }
        func next(_ index: Int) {
            guard index < found.count, let url = installed[found[index]] else { return report() }
            launchApp(url, on: target, moving: display != nil) { problem in
                if problem == nil { opened.append(found[index]) } else { failed.append(found[index]) }
                next(index + 1)
            }
        }
        next(0)
    }
    func openPalette() {
        guard model.managing, palette == nil, let source = model.commandWindow else { return }
        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 570, height: 480), styleMask: [.titled, .fullSizeContentView],
            backing: .buffered, defer: false)
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.level = .floating
        panel.isReleasedWhenClosed = false
        panel.delegate = self
        panel.contentView = NSHostingView(
            rootView: PlacementPalette(model: model, dismiss: { [weak self] in self?.dismissPalette() }, source: source)
        )
        if let screen = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) }) {
            panel.setFrameOrigin(NSPoint(x: screen.visibleFrame.midX - 285, y: screen.visibleFrame.midY - 240))
        } else {
            panel.center()
        }
        palette = panel
        panel.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
    /// A Spotlight-like bar: type a request, Apple's on-device model turns it into
    /// one checked Kolom action.
    @objc func openAsk() { showAsk() }
    /// `text` pre-fills the bar (from the guide's examples); the user still presses Return.
    func showAsk(_ text: String = "") {
        if let askPanel {
            if !text.isEmpty { askModel?.text = text }
            askPanel.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            if text.isEmpty, askModel?.voice.active == false {
                askModel?.text = ""
                askModel?.listen()
            }
            return
        }
        let screens = askDisplayOrder(model.displays.map { (id: $0.id, frame: model.deskFrame($0.frame)) })
        let names = screens.map { id in
            let name = model.displays.first { $0.id == id }?.name ?? id
            return id == model.displays.first?.id ? "\(name) (main)" : name
        }
        let pointer = (model.pointerDisplay().flatMap { screens.firstIndex(of: $0.id) } ?? 0) + 1
        let ask = AskModel(screens: screens, screenNames: names, pointer: pointer)
        ask.text = text
        // The window to move is the one focused before this panel took focus.
        let source = model.commandWindow
        ask.windowName = source.flatMap { model.windows[$0]?.appName }
        ask.desk = { [weak self] in self?.askDesk(screens: screens, names: names, pointer: pointer, source: source) ?? AskDesk(windows: [], screens: names, pointer: pointer) }
        ask.names = { [weak self] ids in self?.askNames(ids) ?? "\(ids.count) windows" }
        ask.remember = { [weak self] in self?.askEarlier = ($0, Date()) }
        ask.prepare = { [weak self] in self?.prepareAsk($0) ?? .run($0) }
        ask.group = { [weak self] open in open ? self?.model.history.beginGroup() : self?.model.history.endGroup() }
        ask.perform = { [weak self] action, opened, done in
            guard let self else { return done(false, "Kolom is not running") }
            self.performAsk(action, screens: screens, source: source, opened: opened, done: done)
        }
        // Only this bar's own panel closes, even if a newer one replaced it.
        ask.onClose = { [weak self, weak ask] ran in
            guard let self, let ask, self.askModel === ask else { return }
            self.askPanel?.orderOut(nil)
            self.askPanel = nil
            self.askModel = nil
            if !ran, self.model.managing, let id = self.model.workspaces[self.model.activeDisplay]?.focus {
                self.model.focus(id)
            }
        }
        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 600, height: 366), styleMask: [.titled, .fullSizeContentView],
            backing: .buffered, defer: false)
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.level = .floating
        panel.isReleasedWhenClosed = false
        panel.delegate = self
        // Above the guide and Performance panels beside the rail.
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue + 4)
        panel.contentView = NSHostingView(rootView: AskView(ask: ask))
        AskInterpreter.prewarm()
        if let screen = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) }) {
            panel.setFrameOrigin(NSPoint(x: screen.visibleFrame.midX - 300, y: screen.visibleFrame.midY))
        } else {
            panel.center()
        }
        askPanel = panel
        askModel = ask
        ask.voice.answered = { [weak panel] in
            panel?.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
        }
        panel.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        // An example from the guide is there to be read and sent with Return.
        if text.isEmpty { ask.listen() }
    }
    /// What is open, for the model: titles as they are now, and what was asked a moment ago.
    func askDesk(screens: [String], names: [String], pointer: Int, source: String?) -> AskDesk {
        let titled = Dictionary(model.titledWindows().map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var windows: [AskDesk.Window] = []
        for (index, screen) in screens.enumerated() {
            guard let d = model.displays.first(where: { $0.id == screen }), let strip = model.workspaces[screen] else { continue }
            let width = model.viewport(d).width
            for column in strip.columns {
                for tile in column.tiles {
                    guard let w = titled[tile.id], let native = model.windows[tile.id] else { continue }
                    windows.append(.init(
                        id: tile.id, app: w.app, title: w.title, kind: Self.appKind(native), screen: index + 1, share: column.width / max(1, width)))
                }
            }
        }
        var desk = AskDesk(windows: windows, screens: names, pointer: pointer, inUse: source, setups: setups.names)
        // A minute or two later "it" is something else.
        if let (earlier, date) = askEarlier, Date().timeIntervalSince(date) < 180 { desk.earlier = earlier }
        let open = Set(windows.map(\.app))
        desk.closed = Self.installedApps().keys.filter { !open.contains($0) }.sorted()
        return desk
    }
    private static var kinds: [String: String] = [:]
    private static func appKind(_ window: NativeWindow) -> String {
        if let known = kinds[window.bundleID] { return known }
        let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: window.bundleID)
        let category = url.flatMap { Bundle(url: $0) }?.object(forInfoDictionaryKey: "LSApplicationCategoryType") as? String
        let kind = AskWords.kind(bundleID: window.bundleID, category: category)
        kinds[window.bundleID] = kind
        return kind
    }
    func askNames(_ ids: [String]) -> String {
        guard ids.count == 1, let w = model.titledWindows().first(where: { $0.id == ids[0] }), !w.title.isEmpty, w.title != w.app else {
            return windowNames(ids.map(model.appName))
        }
        return "\(w.app) “\(shortTitle(w.title))”"
    }
    /// What the model worked out, on windows that are still there.
    func performPlan(_ action: AskAction, screens: [String], done: @escaping (Bool, String) -> Void) {
        func here(_ ids: [String]) -> [String] { ids.filter { model.displayForWindow($0) != nil } }
        let ids = here(askWindows(action) ?? [])
        if askWindows(action) != nil, ids.isEmpty { return done(false, "Those windows are no longer open.") }
        let names = askNames(ids)
        func change(_ name: String, _ work: (inout [String: Workspace]) -> Void) -> Bool {
            var layout = model.workspaces
            work(&layout)
            guard layout.contains(where: { model.workspaces[$0.key]?.matchesIgnoringOffset($0.value) != true }) else { return false }
            model.undoable(name) { model.arrange(layout) }
            return true
        }
        switch action {
        case .gather(_, let stacked):
            // Where most of them are.
            var counts: [String: Int] = [:]
            for id in ids { counts[model.displayForWindow(id)!.id, default: 0] += 1 }
            guard ids.count > 1, let home = model.displays.max(by: { counts[$0.id] ?? 0 < counts[$1.id] ?? 0 }) else {
                return done(false, "Only \(names) is still open.")
            }
            let changed = change(stacked ? "stacking \(names)" : "putting \(names) side by side") { layout in
                for id in ids where model.displayForWindow(id)?.id != home.id { _ = layout[model.displayForWindow(id)!.id]?.remove(id) }
                layout[home.id, default: Workspace()].gather(ids, stacked: stacked, viewportWidth: model.viewport(home).width)
            }
            model.focus(ids[0])
            done(true, changed ? (stacked ? "Stacked \(names)" : "Put \(names) side by side") : "\(names) are already \(stacked ? "stacked" : "side by side")")
        case .tidy(let number):
            let displays = model.displays.filter { d in number.map { screens.indices.contains($0 - 1) && screens[$0 - 1] == d.id } ?? true }
            let changed = change("tidying up") { layout in
                for d in displays { layout[d.id]?.tidy(app: model.appName, viewportWidth: model.viewport(d).width) }
            }
            done(true, changed ? "Tidied up: each app’s windows are together, at one size. Say “undo” to go back" : "It is already tidy")
        case .show(let id):
            model.focus(id)
            done(true, "Here is \(names)")
        case .place(_, let first):
            let changed = change("moving \(names)") { layout in
                for id in first ? ids.reversed() : ids { if let d = model.displayForWindow(id) { layout[d.id]?.carryToEnd(id, first: first) } }
            }
            model.focus(ids[0])
            done(true, changed ? "Moved \(names) to the \(first ? "front" : "end")" : "\(names) \(ids.count == 1 ? "is" : "are") already there")
        case .put(_, let target, let after):
            guard model.displayForWindow(target) != nil else { return done(false, "The other window is no longer open.") }
            model.undoable("moving \(names)") {
                var anchor = target
                for id in after ? ids : ids.reversed() where id != target {
                    model.move(id, to: anchor, placement: after ? .after : .before)
                    anchor = id
                }
            }
            done(true, "Put \(names) \(after ? "after" : "before") \(askNames([target]))")
        case .trade(let a, let b):
            guard ids.count == 2, let home = model.displayForWindow(a), model.displayForWindow(b)?.id == home.id else {
                return done(false, "Those two are on different screens. Move one over first.")
            }
            _ = change("swapping \(names)") { $0[home.id]?.trade(a, b) }
            done(true, "Swapped \(names)")
        case .sizes(_, let resize):
            var changed = false
            model.undoable("resizing \(names)") { for id in ids where model.resizeColumn(id, resize) { changed = true } }
            model.focus(ids[0])
            done(true, changed ? "Resized \(names)" : "\(names) already \(ids.count == 1 ? "has" : "have") that width")
        case .send(_, let number):
            guard screens.indices.contains(number - 1), let d = model.displays.first(where: { $0.id == screens[number - 1] }) else {
                return done(false, "That screen is not connected.")
            }
            let moving = ids.filter { model.displayForWindow($0)?.id != d.id }
            guard !moving.isEmpty else { return done(true, "\(names) \(ids.count == 1 ? "is" : "are") already on \(d.name)") }
            model.undoable("moving \(names)") { for id in moving { model.transfer(id, to: d.id) } }
            done(true, "Moved \(askNames(moving)) to \(d.name)")
        case .closeWindows(let wanted):
            let ids = here(wanted)
            guard !ids.isEmpty else { return done(false, "Those windows are no longer open.") }
            if ids.count == 1 { return closeWindow(ids[0], called: askNames(ids), done: done) }
            let names = askNames(ids)
            ids.forEach { model.close($0) }
            wait(4, until: { ids.allSatisfy { self.model.windows[$0] == nil } }) { _ in
                let left = ids.filter { self.model.windows[$0] != nil }
                if left.count < ids.count { self.model.history.noteFixed("Closed windows cannot be brought back by undo.") }
                guard let first = left.first else { return done(true, "Closed \(names)") }
                self.model.focus(first)
                done(false, "\(self.askNames(left)) \(left.count == 1 ? "has" : "have") not closed. It may be asking about unsaved work")
            }
        default: done(false, "")
        }
    }
    func performAsk(
        _ action: AskAction, screens: [String], source: String?, opened: Bool = false, done: @escaping (Bool, String) -> Void
    ) {
        func display(_ number: Int) -> DisplayModel? {
            screens.indices.contains(number - 1) ? model.displays.first { $0.id == screens[number - 1] } : nil
        }
        switch action {
        case .theme(let theme):
            UserDefaults.standard.set(theme, forKey: "kolomTheme")
            syncAppearance()
            return done(true, "\(theme) theme")
        case .guide:
            if model.guideDisplay == nil { model.toggleGuide() }
            return done(true, "Opened the guide")
        case .performance:
            if model.performanceDisplay == nil { model.togglePerformance() }
            return done(true, "Opened Performance")
        case .pause:
            guard model.enabled else { return done(false, "Kolom is already paused.") }
            pauseSession()
            return done(true, "Paused · every window is going back where it was")
        case .check(let question):
            let stopped = model.frozenApps.compactMap { NSRunningApplication(processIdentifier: $0)?.localizedName }.sorted()
            MacCheckup.read(stopped: stopped) { reading in
                let (text, quit) = macAnswer(question, reading)
                self.askModel?.keep = true
                if let quit, Self.quittableApps().contains(where: { $0.localizedName == quit }) {
                    self.askModel?.offer = [.quit(apps: [quit])]
                }
                done(true, text)
            }
            return
        case .answer(let text):
            askModel?.keep = true
            return done(true, text)
        case .setups:
            askModel?.keep = true
            return done(true, setups.names.isEmpty ? Self.noSetups : "Your setups: \(setups.names.formatted(.list(type: .and))). Say “set up \(setups.names[0])”.")
        case .forget(let name):
            let deleted = setups.delete(name)
            return done(deleted, deleted ? "Deleted the setup “\(name)”" : "The setups could not be written to disk.")
        default: break
        }
        guard model.acting, !model.agentBusy else {
            return done(false, model.agentBusy ? "Kolom is busy with another grid." : "Kolom is paused. Enable it from the menu bar icon first.")
        }
        switch action {
        case .grid(let columns, let rows, let number):
            guard let agent, let d = display(number) else { return done(false, "That screen is not connected.") }
            let reply = agent.createForUser(columns: columns, rows: rows, displayID: d.id) { ok, detail in
                if ok { self.model.history.noteGrid() }
                done(ok, ok ? "\(columns)×\(rows) Terminal grid on \(d.name)" : detail)
            }
            guard reply["ok"] as? Bool == true else { return done(false, reply["error"] as? String ?? "The grid could not start.") }
        case .desktop(let number):
            guard let d = display(number) else { return done(false, "That screen is not connected.") }
            model.activeDisplay = d.id
            model.showDesktop()
            return done(true, "Showing the desktop on \(d.name)")
        case .column(let next, let number):
            guard let d = display(number) else { return done(false, "That screen is not connected.") }
            model.activeDisplay = d.id
            model.navigate(next ? 1 : -1)
            return done(true, next ? "Next column on \(d.name)" : "Previous column on \(d.name)")
        case .focus(let app):
            findWindow(app, or: nil, waiting: opened) { id, problem in
                guard let id else { return done(false, problem) }
                self.model.focus(id)
                let name = self.model.windows[id]?.appName ?? app
                let title = self.model.titledWindows().first { $0.id == id }?.title ?? ""
                done(true, matchApp(app, in: [name]) != nil || title.isEmpty ? "Focused \(name)" : "Focused \(name) · \(shortTitle(title))")
            }
        case .open(let apps, let number):
            if let number, display(number) == nil { return done(false, "That screen is not connected.") }
            openApps(apps, on: number.flatMap(display), done: done)
        case .move(let app, let number):
            guard let d = display(number) else { return done(false, "That screen is not connected.") }
            findWindow(app, or: source, waiting: opened) { id, problem in
                guard let id, let window = self.model.windows[id] else { return done(false, problem) }
                guard self.model.displayForWindow(id)?.id != d.id else { return done(true, "\(window.appName) is already on \(d.name)") }
                self.model.transfer(id, to: d.id)
                done(true, "Moved \(window.appName) to \(d.name)")
            }
        case .resize(let resize, let app):
            findWindow(app, or: source, waiting: opened) { id, problem in
                guard let id, let window = self.model.windows[id] else { return done(false, problem) }
                guard self.model.resizeColumn(id, resize) else { return done(true, "\(window.appName) already has that width") }
                done(true, "Resized \(window.appName)")
            }
        case .reorder(let app, let place):
            findWindow(app, or: source, waiting: opened) { id, problem in
                guard let id else { return done(false, problem) }
                self.reorder(id, place, waiting: opened, done: done)
            }
        case .order(let apps):
            findWindows(apps, waiting: opened) { ids, problem in
                guard let ids else { return done(false, problem) }
                // Each display keeps its own strip: the order holds on each.
                var changed = false
                self.model.undoable("the new order") {
                    for d in self.model.displays where self.model.workspaces[d.id]?.bringToFront(ids) == true { changed = true }
                }
                self.model.focus(ids[0])
                let names = ids.compactMap { self.model.windows[$0]?.appName }.formatted(.list(type: .and))
                done(true, changed ? "In order: \(names)" : "\(names) already were in that order")
            }
        case .closeWindow(let app):
            findWindow(app, or: source, waiting: opened, only: true) { id, problem in
                guard let id, let window = self.model.windows[id] else { return done(false, problem) }
                self.closeWindow(id, called: "a \(window.appName) window", done: done)
            }
        case .quit(let apps):
            let running = Self.quittableApps().filter { apps.contains($0.localizedName ?? "") }
            guard !running.isEmpty else { return done(false, "\(apps.formatted(.list(type: .and))) already quit") }
            // The normal quit: an app with unsaved work asks first.
            running.forEach { $0.terminate() }
            model.history.noteFixed("Quitting cannot be undone. Say “open \(spokenList(apps))” to open \(apps.count == 1 ? "it" : "them") again.")
            wait(5, until: { running.allSatisfy(\.isTerminated) }) { _ in
                let left = running.filter { !$0.isTerminated }
                guard let first = left.first else { return done(true, "Quit \(apps.formatted(.list(type: .and)))") }
                first.activate()
                let names = left.compactMap(\.localizedName).formatted(.list(type: .and))
                done(false, "\(names) has not quit yet. It may be asking you something")
            }
        case .hide(let apps):
            let running = Self.quittableApps().filter { apps.contains($0.localizedName ?? "") }
            running.forEach { $0.hide() }
            if !running.isEmpty { model.history.noteFixed("Say “open \(spokenList(apps))” to show what was hidden.") }
            done(!running.isEmpty, running.isEmpty ? "\(apps.formatted(.list(type: .and))) is not open" : "Hid \(apps.formatted(.list(type: .and)))")
        case .undoGrid:
            let reply = agent?.undoLatestForUser() ?? [:]
            guard reply["ok"] as? Bool == true else { return done(false, reply["error"] as? String ?? "Nothing to undo.") }
            model.history.forgetGrid()
            return done(true, "Removed the last grid from the layout; its Terminal windows stay open")
        case .undo, .redo:
            switch action == .undo ? undoLast() : model.undoLayout(redo: true) {
            case .done(let message): done(true, message)
            case .refused(let message): done(false, message)
            case .grid: done(false, "There is nothing to do again.")
            }
        case .save(let name, _): saveSetup(name, done: done)
        case .setUp(let name): showSetup(name, done: done)
        case .closeTitled(let id, let title):
            guard model.windows[id] != nil else { return done(false, "“\(title)” is no longer open.") }
            closeWindow(id, called: "“\(title)”", done: done)
        case .new(let piece, let app, let window, let count, let number):
            openNew(piece, app: app, from: window, count: count, on: number.flatMap(display), done: done)
        case .sites(let sites, let piece, let app, let window):
            openSites(sites, piece, app: app, from: window, done: done)
        case .gather, .tidy, .show, .place, .put, .trade, .sizes, .send, .closeWindows: performPlan(action, screens: screens, done: done)
        default: done(false, "")
        }
    }
    private func closeWindow(_ id: String, called name: String, done: @escaping (Bool, String) -> Void) {
        let app = model.appName(id)
        model.close(id)
        wait(3, until: { self.model.windows[id] == nil }) { closed in
            if closed {
                self.model.history.noteFixed("A closed window cannot be brought back by undo.")
            } else {
                self.model.focus(id)
            }
            done(closed, closed ? "Closed \(name)" : "\(app) has not closed that window. It may be asking about it")
        }
    }
    /// A new window or tab, by the app's own menu command: what ⌘N or ⌘T does there.
    private func openNew(
        _ piece: NewPiece, app: String, from id: String, count: Int, on display: DisplayModel?, done: @escaping (Bool, String) -> Void
    ) {
        guard let window = model.windows[id] else { return done(false, "That \(app) window is no longer open.") }
        let pid = window.pid
        if let display { model.launchTargets[pid] = (display.id, Date().addingTimeInterval(20)) }
        func ours() -> Set<String> { Set(model.windows.values.filter { $0.pid == pid }.map(\.id)) }
        let before = ours()
        let what = count == 1 ? "a new \(app) \(piece.name)" : "\(count) new \(app) \(piece.name)s"
        model.focus(id)
        // The command goes to the window in front, so the app has to be there first.
        wait(2, until: { NSWorkspace.shared.frontmostApplication?.processIdentifier == pid }) { _ in
            func next(_ made: Int) {
                guard made < count else { return finish() }
                guard self.model.bridge.openNew(piece, pid: pid) else {
                    return done(false, made > 0 ? "Only \(made) of \(what) opened" : "\(app) has no command for a new \(piece.name)")
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { next(made + 1) }
            }
            func finish() {
                if piece == .tab { return done(true, "Opened \(what)") }
                self.model.scheduleRefresh()
                self.wait(5, until: { ours().subtracting(before).count >= count }) { opened in
                    guard let new = ours().subtracting(before).sorted().last else { return done(false, "\(app) was asked for \(what), but none has appeared") }
                    self.model.focus(new)
                    done(true, "Opened \(what)")
                }
            }
            next(0)
        }
    }
    /// Pages in tabs of the browser window in use, or of a new one.
    private func openSites(_ sites: [AskSite], _ piece: NewPiece, app: String?, from id: String?, done: @escaping (Bool, String) -> Void) {
        let names = spokenList(sites.map(\.name))
        let running = id.flatMap { model.windows[$0] }
        let browser = running.flatMap { NSRunningApplication(processIdentifier: $0.pid)?.bundleURL } ?? app.flatMap { Self.installedApps()[$0] }
            ?? NSWorkspace.shared.urlForApplication(toOpen: sites[0].url)
        guard let browser else { return done(false, "There is no browser to open \(names) in.") }
        let called = app ?? browser.deletingPathExtension().lastPathComponent
        func load(_ place: String) {
            // In order, one by one: a browser may shuffle a list.
            func next(_ index: Int) {
                guard index < sites.count else {
                    model.scheduleRefresh()
                    return done(true, "Opened \(names) in \(place)")
                }
                NSWorkspace.shared.open([sites[index].url], withApplicationAt: browser, configuration: NSWorkspace.OpenConfiguration()) { _, error in
                    DispatchQueue.main.async {
                        if let error { return done(false, "\(called) could not open \(sites[index].name): \(error.localizedDescription)") }
                        next(index + 1)
                    }
                }
            }
            next(0)
        }
        // The page goes to the browser window in front.
        guard let id, let running else { return load(called) }
        if piece == .window {
            return openNew(.window, app: called, from: id, count: 1, on: nil) { ok, problem in ok ? load("a new \(called) window") : done(false, problem) }
        }
        model.focus(id)
        wait(2, until: { NSWorkspace.shared.frontmostApplication?.processIdentifier == running.pid }) { _ in
            load(sites.count == 1 ? "a new \(called) tab" : "new \(called) tabs")
        }
    }
    static let noSetups = "No setups are saved yet. Arrange your windows, then say “save this as Writing”."
    func reorder(_ id: String, _ place: AskPlace, waiting: Bool, done: @escaping (Bool, String) -> Void) {
        guard let home = model.displayForWindow(id)?.id, let before = model.workspaces[home] else {
            return done(false, "That window is not in a strip.")
        }
        let name = model.windows[id]?.appName ?? "the window"
        func step(_ work: () -> Bool?) -> Bool { model.undoable("moving \(name)", work) == true }
        func report(_ moved: Bool, _ words: String) {
            if moved { model.focus(id) }
            done(true, moved ? "Moved \(name) \(words)" : "\(name) is already there")
        }
        switch place {
        case .step(let direction): report(step { model.workspaces[home]?.carry(id, direction) }, direction.rawValue)
        case .first: report(step { model.workspaces[home]?.carryToEnd(id, first: true) }, "to the front")
        case .last: report(step { model.workspaces[home]?.carryToEnd(id, first: false) }, "to the end")
        case .swap(let app):
            findWindow(app, or: nil, waiting: waiting) { other, problem in
                guard let other, other != id else { return done(false, problem) }
                guard self.model.displayForWindow(other)?.id == home else {
                    return done(false, "\(name) and \(app) are on different screens. Move one over first.")
                }
                let swapped = step { self.model.workspaces[home]?.trade(id, other) }
                if swapped { self.model.focus(id) }
                done(swapped, swapped ? "Swapped \(name) and \(self.model.windows[other]?.appName ?? app)" : "They could not trade places.")
            }
        case .beside(let app, let side):
            findWindow(app, or: nil, waiting: waiting) { target, problem in
                guard let target, target != id else { return done(false, problem) }
                self.model.move(id, to: target, placement: side)
                let other = self.model.windows[target]?.appName ?? app
                guard let there = self.model.displayForWindow(target)?.id, let space = self.model.workspaces[there],
                    let a = space.columnIndex(id), let b = space.columnIndex(target)
                else { return done(false, "\(name) could not go there.") }
                if side == .above || side == .below, a != b {
                    return done(true, "\(other)'s column is full, so \(name) is beside it")
                }
                let same = there == home && space.matchesIgnoringOffset(before)
                done(true, same ? "\(name) is already there" : "Put \(name) \(side.rawValue) \(other)")
            }
        }
    }
    /// Quitting and hiding take apps that are open, by the name macOS shows, so what is
    /// asked and what happens are the same. Unless every name fits, nothing happens.
    func prepareAsk(_ action: AskAction) -> AskOutcome {
        func open(_ names: [String]) -> (found: [String], problem: String?) {
            let running = Self.quittableApps().compactMap(\.localizedName)
            var found: [String] = [], missing: [String] = []
            for name in names {
                if let app = matchApp(name, in: running) {
                    if !found.contains(app) { found.append(app) }
                } else {
                    missing.append(name)
                }
            }
            return (found, missing.isEmpty ? nil : "\(missing.formatted(.list(type: .and))) \(missing.count == 1 ? "is" : "are") not open.")
        }
        switch action {
        case .quit(let names):
            let (found, problem) = open(names)
            return problem.map { .explain($0) } ?? .run(.quit(apps: found))
        case .hide(let names):
            let (found, problem) = open(names)
            // Finder and Kolom cannot be hidden with the rest: "hide everything" is what is left.
            return found.isEmpty || (names.count < 3 && problem != nil) ? .explain(problem ?? "") : .run(.hide(apps: found))
        case .save(let name, _):
            guard !name.isEmpty else { return .explain("What should I call it? Say “save this as Writing”.") }
            // Only the very same name replaces one: "Write" beside "Writing" is new.
            let same = setups.names.first { $0.compare(name, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame }
            return .run(.save(name: same ?? name, replacing: same != nil))
        case .setUp(let name), .forget(let name):
            guard let found = matchSetup(name, in: setups.names) else {
                return .explain(
                    setups.names.isEmpty
                        ? Self.noSetups : "There is no setup called “\(name)”. You have \(setups.names.formatted(.list(type: .and))).")
            }
            if case .forget = action { return .run(.forget(name: found)) }
            return .run(.setUp(name: found))
        case .closeWindow(let app?):
            // By its title: which window that is gets named before it closes.
            let windows = model.titledWindows()
            guard matchApp(app, in: Array(Set(windows.map(\.app))) + Self.quittableApps().compactMap(\.localizedName)) == nil else { return .run(action) }
            let ids = matchTitles(app, in: windows)
            guard let window = windows.first(where: { $0.id == ids.first }) else { return .run(action) }
            guard ids.count == 1 else { return .explain(Self.several(app, windows.filter { ids.contains($0.id) })) }
            return .run(.closeTitled(id: window.id, title: shortTitle(window.title)))
        default: return .run(action)
        }
    }
    static func several(_ words: String, _ windows: [(id: String, app: String, title: String)]) -> String {
        let named = windows.prefix(3).map { "\($0.app) “\(shortTitle($0.title, limit: 32))”" }
        return "\(windows.count) windows fit “\(words)”: \(named.joined(separator: ", "))\(windows.count > 3 ? " and more" : ""). Say more of the title."
    }
    /// Open apps with windows, without Kolom itself and Finder.
    static func quittableApps() -> [NSRunningApplication] {
        NSWorkspace.shared.runningApplications.filter {
            $0.activationPolicy == .regular && $0.processIdentifier != getpid() && $0.bundleIdentifier != "com.apple.finder"
        }
    }
    /// The window a request means: an app's, the one in use first, or `source` when no
    /// app was named. A name that is no open app's is looked for in the titles. `only`: refuse to
    /// choose between several, for closing, and never go by title.
    func findWindow(
        _ app: String?, or source: String?, waiting: Bool, only: Bool = false, found: @escaping (String?, String) -> Void
    ) {
        guard let app else {
            let known = source.flatMap { model.windows[$0] == nil ? nil : $0 }
            return found(known, known == nil ? "There is no window in use." : "")
        }
        var titled: [(id: String, app: String, title: String)] = []
        func candidates() -> [String] {
            let ids = model.displays.flatMap { model.workspaces[$0.id]?.windowIDs ?? [] }.filter { model.windows[$0] != nil }
            guard let name = matchApp(app, in: Array(Set(ids.compactMap { model.windows[$0]?.appName }))) else {
                if only { return [] }
                titled = model.titledWindows()
                return matchTitles(app, in: titled)
            }
            titled = []
            return ids.filter { model.windows[$0]?.appName == name }
        }
        // An app opened a step ago shows its window when it is ready.
        wait(waiting ? 8 : 0, until: { !candidates().isEmpty }) { _ in
            let ids = candidates()
            guard let first = ids.first else {
                let none = "No \(app) window is in Kolom's columns right now."
                return found(nil, none)
            }
            if !titled.isEmpty, ids.count > 1 { return found(nil, Self.several(app, titled.filter { ids.contains($0.id) })) }
            if only, ids.count > 1 {
                return found(nil, "\(app) has \(ids.count) windows. Focus the one to close, then say “close this window”.")
            }
            found(ids.first { $0 == self.model.lastFocusedWindow } ?? first, "")
        }
    }
    private func findWindows(_ apps: [String], waiting: Bool, found: @escaping ([String]?, String) -> Void) {
        var ids: [String] = []
        func next(_ index: Int) {
            guard index < apps.count else { return found(ids, "") }
            findWindow(apps[index], or: nil, waiting: waiting) { id, problem in
                guard let id else { return found(nil, problem) }
                if !ids.contains(id) { ids.append(id) }
                next(index + 1)
            }
        }
        next(0)
    }
    func wait(_ seconds: TimeInterval, until ready: @escaping () -> Bool, then: @escaping (Bool) -> Void) {
        let end = Date().addingTimeInterval(seconds)
        func check() {
            if ready() { return then(true) }
            guard Date() < end else { return then(false) }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { check() }
        }
        check()
    }
    func dismissPalette() {
        palette?.orderOut(nil)
        palette = nil
        if model.managing, let id = model.workspaces[model.activeDisplay]?.focus { model.focus(id) }
    }
}
