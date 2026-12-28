import AppKit
import ApplicationServices
import Combine
import SwiftUI
import KolomCore

/// Rails, Performance, the Disk Map, the guide and resize handles on screen.
extension AppDelegate {
    func syncAppearance() {
        if model.enabled {
            appearance.apply(UserDefaults.standard.string(forKey: "kolomTheme") ?? "Light")
        } else {
            appearance.restore()
        }
    }
    /// Nothing but the strip's own panels can have changed since the last frame.
    private var onlyStripMoves: Bool {
        model.inMotion && model.managing && registered && recoveryHelper?.isRunning == true
            && Date() > model.displayIntentUntil && performancePanelDisplay == model.performanceDisplay
            && guidePanelDisplay == model.guideDisplay && model.diskMapShown == (diskMapPanel != nil)
            && (diskMapPanel == nil || diskMapModel?.target == model.diskMap)
    }
    func syncPanels() {
        if onlyStripMoves {
            syncStripPanels()
            return
        }
        syncAppearance()
        syncPerformancePanel()
        syncDiskMapPanel()
        syncGuidePanel()
        if model.enabled && recoveryHelper?.isRunning != true {
            let helper = Process()
            helper.executableURL = Bundle.main.executableURL
            helper.arguments = ["--recovery-watchdog", String(getpid())]
            do {
                try helper.run()
                recoveryHelper = helper
            } catch {
                model.status = "Recovery helper could not start · quit restoration remains available"
            }
        }
        if !model.enabled && model.originals.isEmpty {
            recoveryHelper?.terminate()
            recoveryHelper = nil
        }
        if model.managing && !registered {
            stripInput.start()
            registered = true
            syncHotkeys()
        }
        // Paused or suspended (asleep, locked, switched away): no rails, shortcuts or gestures.
        if !model.managing {
            palette?.orderOut(nil)
            palette = nil
            stripInput.stop()
            resizePanels.values.forEach { $0.close() }
            resizePanels = [:]
            frozenPanels.values.forEach { $0.close() }
            frozenPanels = [:]
            registered = false
            syncHotkeys()
            railPanels.values.forEach { $0.close() }
            railPanels = [:]
            commandPanels.values.forEach { $0.close() }
            commandPanels = [:]
            return
        }
        syncStripPanels()
    }
    /// On while windows are managed, off while the guide waits for a new key.
    func syncHotkeys() {
        let store = ShortcutStore.shared
        guard registered, store.recording == nil else {
            hotkeys.unregister()
            return
        }
        hotkeys.register(store.shortcuts)
        var taken = hotkeys.failures
        for binding in store.shortcuts.bindings where ShortcutStore.switchesLanguage(binding.combo) { taken.insert(binding.command) }
        if store.unavailable != taken { store.unavailable = taken }
        if !taken.isEmpty {
            let names = ShortcutCommand.allCases.filter(taken.contains).map(store.text)
            model.status = "Another app or macOS uses \(names.joined(separator: ", ")). Choose other keys in the guide, under Moves."
        }
    }
    /// The rails, their command shelves and the resize handles, for the strips as they are.
    func syncStripPanels() {
        // Raising a panel asks the WindowServer; mid-scroll the order does not change.
        let raise = !model.inMotion
        // A full-screen app has its display to itself.
        let strips = model.displays.filter { !model.fullScreen.contains($0.id) }
        let liveDisplays = Set(strips.map(\.id))
        for id in Array(railPanels.keys) where !liveDisplays.contains(id) {
            railPanels.removeValue(forKey: id)?.close()
        }
        for id in Array(commandPanels.keys) where !liveDisplays.contains(id) {
            commandPanels.removeValue(forKey: id)?.close()
        }
        for d in strips {
            guard d.screen != nil else { continue }
            let area = NSRect(
                x: d.frame.minX, y: (NSScreen.screens.first?.frame.maxY ?? 0) - d.frame.maxY, width: d.frame.width,
                height: d.frame.height)
            let panel = railPanels[d.id] ?? makeRail()
            if railPanels[d.id] == nil {
                panel.contentView = NSHostingView(rootView: RailView(model: model, displayID: d.id))
                panel.navigate = { [weak model] delta in
                    model?.activeDisplay = d.id
                    model?.navigate(delta)
                }
            }
            place(panel, NSRect(x: area.minX, y: area.minY, width: 48, height: area.height))
            if raise || !panel.isVisible { panel.orderFrontRegardless() }
            railPanels[d.id] = panel
            if model.commandDisplay == d.id {
                let commands = commandPanels[d.id] ?? makePanel()
                if commandPanels[d.id] == nil {
                    commands.contentView = NSHostingView(rootView: CommandsView(model: model, displayID: d.id))
                }
                place(commands, NSRect(x: area.minX + 48, y: area.minY, width: 224, height: area.height))
                if raise || !commands.isVisible { commands.orderFrontRegardless() }
                commandPanels[d.id] = commands
            } else {
                commandPanels.removeValue(forKey: d.id)?.close()
            }
        }
        syncResizeHandles(raise: raise)
        syncFrozenCards(raise: raise)
    }
    /// A card where a window of an app that stopped answering would be: that window cannot
    /// be moved there, and its place would look empty.
    func syncFrozenCards(raise: Bool) {
        var needed = Set<String>()
        let top = NSScreen.screens.first?.frame.maxY ?? 0
        if !model.frozenApps.isEmpty || !model.stuckWindows.isEmpty {
            for d in model.displays where !model.fullScreen.contains(d.id) {
                let area = model.viewport(d)
                for (id, rect) in model.workspaces[d.id]?.frames(in: area) ?? [:] {
                    guard let window = model.windows[id], model.frozenApps.contains(window.pid) || model.stuckWindows.contains(id),
                        let frame = frozenCardFrame(rect, viewport: area) ?? model.strandedCards[id]
                    else { continue }
                    needed.insert(id)
                    let trouble: FrozenCard.Trouble =
                        model.frozenApps.contains(window.pid)
                        ? .silent : frozenCardFrame(rect, viewport: area) == nil ? .stranded : .misdrawn
                    let panel = frozenPanels[id] ?? makePanel()
                    // The same place can go from one to the other: a resumed app's window can be stuck.
                    if (panel.contentView as? NSHostingView<FrozenCard>)?.rootView.trouble != trouble {
                        let pid = window.pid
                        panel.contentView = NSHostingView(
                            rootView: FrozenCard(name: window.appName, icon: window.icon, trouble: trouble) { [weak model] in
                                if trouble == .silent { model?.wake(pid) } else { model?.reopen(pid) }
                            })
                    }
                    place(panel, NSRect(x: frame.minX, y: top - frame.maxY, width: frame.width, height: frame.height))
                    if raise || !panel.isVisible { panel.orderFrontRegardless() }
                    frozenPanels[id] = panel
                }
            }
        }
        for id in Array(frozenPanels.keys) where !needed.contains(id) {
            frozenPanels.removeValue(forKey: id)?.close()
        }
    }
    /// Moves a panel only if it is elsewhere, and redraws it only for a new size.
    private func place(_ panel: NSPanel, _ frame: NSRect) {
        if panel.frame == frame { return }
        if panel.frame.size == frame.size {
            panel.setFrameOrigin(frame.origin)
        } else {
            panel.setFrame(frame, display: true)
        }
    }
    /// The Disk Map sits beside Performance, on its display, as wide as the
    /// controller reserves; closing either closes it and frees its scan.
    func syncDiskMapPanel() {
        guard model.diskMapShown, let target = model.diskMap, let id = model.performanceDisplay,
            let display = model.displays.first(where: { $0.id == id })
        else {
            diskMapPanel?.close()
            diskMapPanel = nil
            diskMapModel?.close()
            diskMapModel = nil
            if model.performanceDisplay == nil, model.diskMap != nil { model.diskMap = nil }
            return
        }
        if diskMapModel?.target != target {
            diskMapModel?.close()
            diskMapPanel?.close()
            diskMapPanel = nil
            let map = DiskMapModel(target: target, storage: model.storage)
            map.requestClose = { [weak model] in model?.closeDiskMap() }
            diskMapModel = map
            let panel = DiskMapPanel(
                contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            configure(panel)
            panel.title = "Disk Map"
            panel.level = NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue + 3)
            panel.dismiss = { [weak model] in model?.closeDiskMap() }
            panel.contentView = NSHostingView(rootView: DiskMapView(model: map))
            diskMapPanel = panel
            map.start()
        }
        let top = Double(NSScreen.screens.first?.frame.maxY ?? 0)
        let area = display.frame
        let left = area.minX + 48 + min(model.performanceWidth, max(400, area.width - 64))
        diskMapPanel?.setFrame(
            NSRect(x: left, y: top - area.maxY, width: model.diskMapWidth(display), height: area.height),
            display: true)
        guard model.performanceShown else {
            diskMapPanel?.orderOut(nil)
            return
        }
        if diskMapPanel?.isVisible == false {
            diskMapPanel?.orderFrontRegardless()
            diskMapPanel?.makeKey()
        }
    }
    func syncPerformancePanel() {
        guard let id = model.performanceDisplay, let display = model.displays.first(where: { $0.id == id }) else {
            performancePanel?.close()
            performancePanel = nil
            performancePanelDisplay = nil
            return
        }
        if performancePanelDisplay != id {
            performancePanel?.close()
            performancePanel = nil
        }
        if performancePanel == nil {
            let panel = PerformancePanel(
                contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            configure(panel)
            panel.title = "Performance"
            panel.level = NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue + 3)
            panel.dismiss = { [weak model] in
                model?.performanceDisplay = nil
                model?.apply()
            }
            panel.contentView = NSHostingView(rootView: PerformanceDashboard(close: panel.dismiss!))
            performancePanel = panel
            performancePanelDisplay = id
        }
        let top = Double(NSScreen.screens.first?.frame.maxY ?? 0)
        let area = display.frame
        let width = min(model.performanceWidth, max(400, area.width - 64))
        performancePanel?.setFrame(
            NSRect(x: area.minX + 48, y: top - area.maxY, width: width, height: area.height), display: true)
        if model.performanceShown { performancePanel?.orderFrontRegardless() } else { performancePanel?.orderOut(nil) }
    }
    func syncGuidePanel() {
        guard let id = model.guideDisplay, let display = model.displays.first(where: { $0.id == id }) else {
            guidePanel?.close()
            guidePanel = nil
            guidePanelDisplay = nil
            return
        }
        if guidePanelDisplay != id {
            guidePanel?.close()
            guidePanel = nil
        }
        if guidePanel == nil {
            let panel = PerformancePanel(
                contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            configure(panel)
            panel.title = "Kolom Guide"
            panel.level = NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue + 3)
            panel.dismiss = { [weak model] in
                model?.guideDisplay = nil
                model?.apply()
            }
            let actions = GuideActions(
                requestAccess: { [weak self] in self?.model.requestAccess() },
                checkAccess: { [weak self] in _ = self?.model.checkAccess() },
                start: { [weak self] in
                    guard let self else { return }
                    self.startWhenAuthorized = true
                    if self.model.checkAccess() { self.startAutomatically() } else { self.model.requestAccess() }
                },
                ask: { [weak self] text in self?.showAsk(text) },
                toggleAgent: { [weak self] in self?.toggleAgentControl() },
                record: { [weak self] command in ShortcutStore.shared.record(command, in: self?.guidePanel) },
                agentEnabled: { [weak self] in self?.agent?.enabled == true },
                close: panel.dismiss!)
            panel.contentView = NSHostingView(rootView: GuideView(model: model, actions: actions))
            guidePanel = panel
            guidePanelDisplay = id
        }
        let top = Double(NSScreen.screens.first?.frame.maxY ?? 0)
        let area = display.frame
        let width = min(model.performanceWidth, max(400, area.width - 64))
        guidePanel?.setFrame(
            NSRect(x: area.minX + 48, y: top - area.maxY, width: width, height: area.height), display: true)
        if model.guideShown { guidePanel?.orderFrontRegardless() } else { guidePanel?.orderOut(nil) }
    }
    func syncResizeHandles(raise: Bool) {
        var needed = Set<String>()
        let top = NSScreen.screens.first?.frame.maxY ?? 0
        func show(_ key: String, _ frame: NSRect, on display: String, window: String, vertical: Bool) {
            needed.insert(key)
            let panel = resizePanels[key] ?? makeHandlePanel()
            let handle = (panel.contentView as? ResizeHandle) ?? ResizeHandle()
            // The closures read the layout when used, so they last as long as the window
            // they act on; a column's first window can change under the same key.
            let subject = display + "|" + window
            if handle.subject != subject {
                handle.subject = subject
                handle.vertical = vertical
                connect(handle, display: display, window: window)
            }
            if panel.contentView !== handle { panel.contentView = handle }
            place(panel, frame)
            if !panel.isVisible || (raise && !model.interacting) { panel.orderFrontRegardless() }
            resizePanels[key] = panel
        }
        for d in model.displays where !model.fullScreen.contains(d.id) {
            guard let space = model.workspaces[d.id] else { continue }
            let area = model.viewport(d)
            let frames = space.frames(in: area)
            for col in space.columns {
                guard let tile = col.tiles.first, let rect = frames[tile.id] else { continue }
                let key = "width-" + col.id.uuidString
                let tracking = (resizePanels[key]?.contentView as? ResizeHandle)?.isDragging ?? false
                if let edge = columnResizeHandleFrame(rect, viewport: area, tracking: tracking) {
                    show(
                        key, NSRect(x: edge.minX, y: top - edge.maxY, width: edge.width, height: edge.height),
                        on: d.id, window: tile.id, vertical: false)
                }
                for tile in col.tiles.dropLast() {
                    guard let rect = frames[tile.id], rect.minX < area.maxX, rect.maxX > area.minX else { continue }
                    let left = max(area.minX, rect.minX)
                    let right = min(area.maxX, rect.maxX)
                    show(
                        "height-" + col.id.uuidString + tile.id,
                        NSRect(x: left, y: top - rect.maxY - (StripGap.width + 10) / 2, width: right - left, height: 10), on: d.id,
                        window: tile.id, vertical: true)
                }
            }
        }
        for key in Array(resizePanels.keys) where !needed.contains(key) {
            resizePanels.removeValue(forKey: key)?.close()
        }
        if raise { railPanels.values.forEach { $0.orderFrontRegardless() } }
    }
    private func connect(_ handle: ResizeHandle, display: String, window: String) {
        let vertical = handle.vertical
        handle.value = { [weak model] in
            guard let model, let space = model.workspaces[display] else { return 0 }
            if vertical {
                guard let d = model.displays.first(where: { $0.id == display }) else { return 0 }
                return Double(space.frames(in: model.viewport(d))[window]?.height ?? 0)
            }
            return space.columnIndex(window).map { space.columns[$0].width } ?? 0
        }
        handle.began = { [weak model] in model?.beginResize() }
        handle.changed = { [weak model] value in
            if vertical { model?.height(window, value) } else { model?.width(window, value, reveal: false) }
        }
        handle.ended = { [weak model] in model?.endResize() }
        handle.sample = { [weak model] phase, start, delta in
            model?.recordResize(
                window, axis: vertical ? "height" : "width", phase: phase, start: start, delta: delta)
        }
        handle.setAccessibilityElement(true)
        handle.setAccessibilityRole(.slider)
        handle.setAccessibilityLabel(vertical ? "Resize stacked window height" : "Resize shared column width")
    }
    func makeRail() -> RailPanel {
        let p = RailPanel(
            contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        configure(p)
        // What belongs to the strip stays off full-screen apps. macOS keeps it off from the
        // moment one takes the display, before Kolom hears of the new Space.
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenNone, .ignoresCycle]
        return p
    }
    /// A clear panel takes clicks only where it has drawn, which for a handle is its
    /// 2 × 48 point grip; setting this explicitly makes the whole panel take them.
    func makeHandlePanel() -> RailPanel {
        let p = makeRail()
        p.ignoresMouseEvents = false
        return p
    }
    func makePanel() -> NSPanel {
        let p = NSPanel(
            contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        configure(p)
        // What belongs to the strip stays off full-screen apps. macOS keeps it off from the
        // moment one takes the display, before Kolom hears of the new Space.
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenNone, .ignoresCycle]
        return p
    }
    func configure(_ panel: NSPanel) {
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
    }
}
