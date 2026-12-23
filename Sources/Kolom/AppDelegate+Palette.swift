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
        ask.perform = { [weak self] action, done in
            guard let self else { return done(false, "Kolom is not running") }
            self.performAsk(action, screens: screens, source: source, done: done)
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
    func performAsk(
        _ action: AskAction, screens: [String], source: String?, done: @escaping (Bool, String) -> Void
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
        default: break
        }
        guard model.acting, !model.agentBusy else {
            return done(false, model.agentBusy ? "Kolom is busy with another grid." : "Kolom is paused. Enable it from the menu bar icon first.")
        }
        switch action {
        case .grid(let columns, let rows, let number):
            guard let agent, let d = display(number) else { return done(false, "That screen is not connected.") }
            let reply = agent.createForUser(columns: columns, rows: rows, displayID: d.id) { ok, detail in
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
            let needle = app.lowercased()
            let ordered = model.displays.flatMap { model.workspaces[$0.id]?.windowIDs ?? [] }
            guard let id = ordered.first(where: { model.windows[$0]?.appName.lowercased().contains(needle) == true })
            else { return done(false, "No \(app) window is in Kolom's columns right now.") }
            model.focus(id)
            return done(true, "Focused \(model.windows[id]?.appName ?? app)")
        case .open(let apps, let number):
            if let number, display(number) == nil { return done(false, "That screen is not connected.") }
            openApps(apps, on: number.flatMap(display), done: done)
        case .move(let number):
            guard let d = display(number) else { return done(false, "That screen is not connected.") }
            guard let source, let window = model.windows[source] else { return done(false, "There is no focused window to move.") }
            guard model.displayForWindow(source)?.id != d.id else { return done(false, "\(window.appName) is already on \(d.name).") }
            model.transfer(source, to: d.id)
            return done(true, "Moved \(window.appName) to \(d.name)")
        case .resize(let resize):
            guard let source, let window = model.windows[source] else { return done(false, "There is no focused window to resize.") }
            guard model.resizeColumn(source, resize) else { return done(false, "\(window.appName) already has that width.") }
            return done(true, "Resized \(window.appName)")
        case .undoGrid:
            let reply = agent?.undoLatestForUser() ?? [:]
            guard reply["ok"] as? Bool == true else { return done(false, reply["error"] as? String ?? "Nothing to undo.") }
            return done(true, "Removed the last grid from the layout; its Terminal windows stay open")
        default: done(false, "")
        }
    }
    func dismissPalette() {
        palette?.orderOut(nil)
        palette = nil
        if model.managing, let id = model.workspaces[model.activeDisplay]?.focus { model.focus(id) }
    }
}
