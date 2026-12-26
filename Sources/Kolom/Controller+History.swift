import AppKit
import KolomCore

/// Taking back changes to the layout, and showing a saved setup.
extension KolomController {
    func appName(_ id: String) -> String { windows[id]?.appName ?? "a window" }
    /// The Space each connected display shows; a change is only taken back where it was made.
    private var shownSpaces: [String: UInt64] {
        let connected = Set(displays.map(\.id))
        return strips.shown.filter { connected.contains($0.key) }
    }
    /// Runs something the user asked for that rearranges or resizes windows, and remembers
    /// how things were. Inside another such change, or a drag, it is part of that.
    @discardableResult func undoable<T>(_ name: String, continuous: Bool = false, _ work: () -> T) -> T {
        guard !recordingChange, !interacting else { return work() }
        recordingChange = true
        let before = workspaces
        let result = work()
        recordingChange = false
        noteChange(name, from: before, continuous: continuous)
        return result
    }
    func noteChange(_ name: String, from before: [String: Workspace], continuous: Bool = false) {
        history.record(
            name, before: before, after: workspaces, spaces: shownSpaces, at: Date().timeIntervalSinceReferenceDate,
            continuous: continuous)
    }
    enum UndoResult { case done(String), refused(String), grid }
    @discardableResult func undoLayout(redo: Bool = false) -> UndoResult {
        guard acting || demo, !agentBusy, !interacting else { return .refused("Kolom cannot change the layout right now.") }
        let now = Date().timeIntervalSinceReferenceDate
        let outcome = redo ? history.redo(workspaces, spaces: shownSpaces, at: now) : history.undo(workspaces, spaces: shownSpaces, at: now)
        switch outcome {
        case .done(let name, let layout):
            arrange(layout)
            status = redo ? "Did it again: \(name)" : "Undid \(name)"
            return .done(status)
        case .fixed(let message): return .refused(message)
        case .grid: return .grid
        case .elsewhere(let name):
            return .refused("The last change (\(name)) was on a desktop or display that is not shown now. Go back to it, then undo.")
        case .nothing: return .refused(redo ? "There is nothing to do again." : "There is no change to undo.")
        }
    }
    /// Gives the displays these strips, which hold the same windows as now, and moves the windows.
    func arrange(_ layout: [String: Workspace]) {
        animation?.invalidate()
        animation = nil
        let before = workspaces
        var changed: [String] = []
        for d in displays {
            guard let strip = layout[d.id] else { continue }
            if before[d.id].map({ !$0.sameLayout(as: strip) }) ?? true { changed.append(d.id) }
            for id in strip.windowIDs {
                guard let origin = displayForWindow(id), origin.id != d.id, let old = before[origin.id] else { continue }
                displayMemory.noteTransfer(id, from: origin.id, in: old, to: d.id)
                expected.removeValue(forKey: id)
                offStrip.remove(id)
                displayIntentUntil = max(displayIntentUntil, Date().addingTimeInterval(1.2))
            }
        }
        workspaces = layout
        for d in displays { workspaces[d.id]?.clampOffset(viewportWidth: viewport(d).width, desktopTail: true) }
        apply()
        saveLayout()
        // The keyboard stays where the change is seen.
        let home = changed.contains(activeDisplay) ? activeDisplay : changed.first
        if let home, let id = workspaces[home]?.focus { focus(id) }
    }
    /// Managed windows with their titles as they are now: a browser changes them unnoticed.
    func titledWindows() -> [(id: String, app: String, title: String)] {
        displays.flatMap { workspaces[$0.id]?.windowIDs ?? [] }.compactMap { id in
            guard let w = windows[id] else { return nil }
            guard !bridge.unresponsivePIDs.contains(w.pid), w.pid != getpid(),
                let title = bridge.value(w.element, kAXTitleAttribute) as? String, !title.isEmpty
            else { return (id, w.appName, w.title) }
            return (id, w.appName, title)
        }
    }
    func liveWindows() -> [SavedSetup.Live] {
        titledWindows().compactMap { w in
            windows[w.id].map { SavedSetup.Live(id: w.id, bundleID: $0.bundleID, app: w.app, title: w.title) }
        }
    }
    /// Displays as they stand on the desk, with the room columns have.
    func deskOrder() -> [(id: String, width: Double)] {
        askDisplayOrder(displays.map { (id: $0.id, frame: deskFrame($0.frame)) }).compactMap { id in
            displays.first { $0.id == id }.map { (id, viewport($0).width) }
        }
    }
}
