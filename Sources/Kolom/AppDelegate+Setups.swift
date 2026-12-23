import AppKit
import CoreSpotlight
import KolomCore

/// Saved setups, wherever they are asked for: the bar, the menu, Spotlight and links.
extension AppDelegate {
    func saveSetup(_ name: String, done: (Bool, String) -> Void) {
        let displays = model.deskOrder()
        let live = Dictionary(model.liveWindows().map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let setup = SavedSetup(name: name, workspaces: model.workspaces, displays: displays, windows: live)
        let count = setup.windows.count
        guard count > 0 else { return done(false, "There are no windows in Kolom's columns to save.") }
        guard setups.save(setup) else { return done(false, "The setup could not be written to disk.") }
        let screens = setup.strips.count
        done(true, "Saved “\(name)”: \(count) window\(count == 1 ? "" : "s")\(screens > 1 ? " on \(screens) screens" : "")")
    }
    /// Opens what is missing, waits for it, then puts every window in its place. Windows the
    /// setup does not know stay open, after the others.
    func showSetup(_ name: String, done: @escaping (Bool, String) -> Void) {
        guard let setup = setups[name] else { return done(false, "There is no setup called “\(name)”.") }
        let displays = model.deskOrder()
        let targets = setup.targets(displays.map(\.id))
        func open(_ bundle: String) -> Int { model.liveWindows().filter { $0.bundleID == bundle }.count }
        var notes: [String] = []
        var awaited: [String] = []
        for app in setup.apps where open(app.bundleID) == 0 {
            let running = NSRunningApplication.runningApplications(withBundleIdentifier: app.bundleID)
            let pids = running.map { "\($0.processIdentifier):" }
            if model.strips.elsewhere.contains(where: { id in pids.contains { id.hasPrefix($0) } }) {
                notes.append("\(app.name) is on another desktop")
                continue
            }
            if let hidden = running.first(where: \.isHidden) {
                hidden.unhide()
                awaited.append(app.bundleID)
                continue
            }
            guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: app.bundleID),
                let strip = setup.strips.first(where: { $0.columns.contains { $0.windows.contains { $0.bundleID == app.bundleID } } }),
                let target = targets[strip.display]
            else {
                notes.append("\(app.name) is not installed")
                continue
            }
            awaited.append(app.bundleID)
            launchApp(url, on: target, moving: false) { _ in }
        }
        // An app can bring back several windows, one after another.
        var seen: [String: Date] = [:]
        wait(awaited.isEmpty ? 0 : 15, until: {
            guard self.model.acting else { return true }
            return awaited.allSatisfy { bundle in
                let count = open(bundle)
                guard count > 0 else { return false }
                if seen[bundle] == nil { seen[bundle] = Date() }
                return count >= setup.count(of: bundle) || Date().timeIntervalSince(seen[bundle]!) > 1.5
            }
        }) { _ in
            guard self.model.acting || SmokeMode.active, !self.model.agentBusy else { return done(false, "Kolom was paused, so nothing was moved.") }
            let displays = self.model.deskOrder()
            let (strips, missing) = setup.arrangement(live: self.model.liveWindows(), displays: displays)
            guard !strips.isEmpty else {
                return done(false, (["None of the windows of “\(name)” are open"] + notes).joined(separator: ". ") + ".")
            }
            let layout = rearranged(strips, in: self.model.workspaces, othersLast: true)
            self.model.undoable("setting up \(name)") { self.model.arrange(layout) }
            for app in setup.apps where !notes.contains(where: { $0.hasPrefix(app.name + " is ") }) {
                let short = missing.filter { $0.bundleID == app.bundleID }.count
                guard short > 0 else { continue }
                notes.append(
                    short == setup.count(of: app.bundleID)
                        ? "\(app.name) has not shown a window" : "\(app.name) has \(short) window\(short == 1 ? "" : "s") fewer than when you saved it")
            }
            if !notes.isEmpty { self.askModel?.keep = true }
            done(true, (["Set up “\(name)”"] + notes).joined(separator: ". "))
        }
    }

    // MARK: Links, Spotlight and Shortcuts

    func application(_ application: NSApplication, open urls: [URL]) {
        for link in urls.compactMap(KolomLink.init) { follow(link) }
    }
    func application(
        _ application: NSApplication, continue activity: NSUserActivity,
        restorationHandler: @escaping ([any NSUserActivityRestoring]) -> Void
    ) -> Bool {
        guard activity.activityType == CSSearchableItemActionType,
            let name = activity.userInfo?[CSSearchableItemActivityIdentifier] as? String
        else { return false }
        follow(.setUp(name))
        return true
    }
    func follow(_ link: KolomLink) {
        guard !SmokeMode.active else { return }
        // The link may have started Kolom, which first takes stock of the windows.
        wait(20, until: { self.model.acting && !self.model.agentBusy }) { ready in
            guard ready else { return self.tell("Kolom is paused", "Enable window management from Kolom’s menu bar icon, then try again.") }
            switch link {
            case .ask(let text): self.showAsk(text)
            case .undo:
                if case .refused(let message) = self.undoLast() { self.tell("Nothing was undone", message) }
            case .setUp(let name): self.runSetup(name)
            }
        }
    }
    /// Without the bar. What goes wrong is said in an alert, the rest in the menu's status line.
    func runSetup(_ name: String) {
        switch prepareAsk(.setUp(name: name)) {
        case .explain(let message): tell("No such setup", message)
        case .run(let action):
            performAsk(action, screens: [], source: nil) { ok, message in
                self.model.status = message
                if !ok { self.tell("“\(name)” could not be set up", message) }
            }
        }
    }
    func undoLast() -> KolomController.UndoResult {
        let result = model.undoLayout()
        guard case .grid = result else { return result }
        let reply = agent?.undoLatestForUser() ?? [:]
        return reply["ok"] as? Bool == true
            ? .done("Removed the last grid from the layout; its Terminal windows stay open")
            : .refused(reply["error"] as? String ?? "Nothing to undo.")
    }
    func tell(_ title: String, _ text: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }

    // MARK: Menu

    func setupsMenu() -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        func item(_ title: String, _ action: Selector, _ name: String? = nil, in menu: NSMenu) {
            let entry = NSMenuItem(title: title, action: action, keyEquivalent: "")
            entry.target = self
            entry.representedObject = name
            menu.addItem(entry)
        }
        for name in setups.names { item(name, #selector(setupChosen), name, in: menu) }
        if !setups.names.isEmpty { menu.addItem(.separator()) }
        item("Save These Windows As…", #selector(saveSetupFromMenu), in: menu)
        guard !setups.names.isEmpty else { return menu }
        for (title, action) in [
            ("Copy Link for Shortcuts", #selector(copySetupLink)), ("Delete", #selector(deleteSetup)),
        ] {
            let parent = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            let names = NSMenu()
            names.autoenablesItems = false
            for name in setups.names { item(name, action, name, in: names) }
            parent.submenu = names
            menu.addItem(parent)
        }
        return menu
    }
    @objc func undoLayoutChange() {
        if case .refused(let message) = undoLast() { model.status = message }
    }
    @objc func setupChosen(_ sender: NSMenuItem) {
        if let name = sender.representedObject as? String { runSetup(name) }
    }
    @objc func copySetupLink(_ sender: NSMenuItem) {
        guard let name = sender.representedObject as? String else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(KolomLink.setup(name), forType: .string)
        model.status = "Copied the link of “\(name)” · use it in a shortcut’s Open URLs action"
    }
    @objc func deleteSetup(_ sender: NSMenuItem) {
        guard let name = sender.representedObject as? String else { return }
        let alert = NSAlert()
        alert.messageText = "Delete the setup “\(name)”?"
        alert.informativeText = "Your windows stay as they are. A deleted setup cannot be brought back."
        alert.addButton(withTitle: "Delete")
        alert.addButton(withTitle: "Cancel")
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertFirstButtonReturn, !setups.delete(name) { tell("Not deleted", "The setups could not be written to disk.") }
    }
    @objc func saveSetupFromMenu() {
        let alert = NSAlert()
        alert.messageText = "Save these windows as a setup"
        alert.informativeText = "Kolom keeps which apps are open, their order, widths and screens. Documents and tabs are not part of it."
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 240, height: 24))
        field.placeholderString = "Writing"
        alert.accessoryView = field
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Cancel")
        alert.window.initialFirstResponder = field
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        switch prepareAsk(.save(name: setupName(field.stringValue))) {
        case .explain(let message): tell("Not saved", message)
        case .run(.save(let name, let replacing)):
            if replacing {
                let question = NSAlert()
                question.messageText = "Replace the setup “\(name)”?"
                question.informativeText = "It will hold the windows open now instead."
                question.addButton(withTitle: "Replace")
                question.addButton(withTitle: "Cancel")
                guard question.runModal() == .alertFirstButtonReturn else { return }
            }
            saveSetup(name) { ok, message in
                model.status = message
                if !ok { tell("Not saved", message) }
            }
        default: break
        }
    }
}
