import AppKit
import ApplicationServices
import SwiftUI
import KolomCore

/// Room beside the rail for Performance, the Disk Map, the guide and commands.
extension KolomController {
    /// As wide as leaves a usable column beside it, within 520–1200 points.
    func diskMapWidth(_ display: DisplayModel) -> Double {
        max(520, min(1200, display.frame.width - 48 - performanceWidth - 400))
    }
    func openDiskMap(_ target: DiskMapModel.Target) {
        if !performanceShown { togglePerformance() }
        diskMap = target
        if enabled, let id = performanceDisplay, let d = displays.first(where: { $0.id == id }),
            let focus = workspaces[id]?.focus
        {
            workspaces[id]?.reveal(focus, viewportWidth: viewport(d).width)
        }
        apply()
    }
    func closeDiskMap() {
        guard diskMap != nil else { return }
        diskMap = nil
        apply()
    }
    /// The widest column a display can show whole: its viewport without side panels,
    /// so opening the guide or Performance never narrows the remembered widths.
    func maxColumnWidth(_ display: DisplayModel) -> Double { max(260, display.frame.width - 48 - 32) }
    func viewport(_ display: DisplayModel) -> CGRect {
        var shelf: Double =
            performanceDisplay == display.id || guideDisplay == display.id
            ? performanceWidth : (commandDisplay == display.id ? 224 : 0)
        if diskMapShown, performanceDisplay == display.id { shelf += diskMapWidth(display) }
        let gap = StripGap.width
        return CGRect(
            x: display.frame.minX + 48 + shelf + gap, y: display.frame.minY + gap,
            width: max(260, display.frame.width - 48 - shelf - 2 * gap),
            height: max(160, display.frame.height - 2 * gap))
    }
    static let gapKey = "stripGap"
    /// The gaps chosen last time, before anything is laid out.
    static func loadGap() {
        StripGap.use((UserDefaults.standard.object(forKey: gapKey) as? Double).flatMap(StripGap.init) ?? .standard)
    }
    /// Changes the gaps on every display and Space; columns keep their share of the screen.
    func setGap(_ gap: StripGap) {
        let old = StripGap.width
        guard gap.rawValue != old, !agentBusy, !interacting else { return }
        animation?.invalidate()
        animation = nil
        let before = Dictionary(uniqueKeysWithValues: displays.map { ($0.id, viewport($0).width) })
        StripGap.use(gap)
        if !SmokeMode.active { UserDefaults.standard.set(gap.rawValue, forKey: Self.gapKey) }
        let after = Dictionary(uniqueKeysWithValues: displays.map { ($0.id, viewport($0).width) })
        func change(_ display: String, _ space: inout Workspace) {
            guard let before = before[display], let after = after[display] else { return }
            space.regap(from: old, to: gap.rawValue, viewport: before, newViewport: after)
            space.clampOffset(viewportWidth: after, desktopTail: true)
        }
        for id in Array(workspaces.keys) { change(id, &workspaces[id]!) }
        strips.regapWaiting(change)
        objectWillChange.send()
        apply()
        saveLayout()
    }
    func togglePerformance(_ displayID: String? = nil) {
        let target = displayID ?? pointerDisplay()?.id ?? displays.first?.id
        guard let target else { return }
        // Out of a full-screen app's way: asking for it brings it back, not closes it.
        let away = sidePanelsAway.remove(target) != nil
        performanceDisplay = performanceDisplay == target && !away ? nil : target
        if performanceDisplay == nil { diskMap = nil }
        guideDisplay = nil
        commandDisplay = nil
        if enabled, let d = displays.first(where: { $0.id == target }), let id = workspaces[target]?.focus {
            workspaces[target]?.reveal(id, viewportWidth: viewport(d).width)
        }
        apply()
    }
    /// The guide shares Performance's place beside the rail; one of them shows at a time.
    func toggleGuide(_ displayID: String? = nil) {
        let target = displayID ?? pointerDisplay()?.id ?? displays.first?.id
        guard let target else { return }
        let away = sidePanelsAway.remove(target) != nil
        guideDisplay = guideDisplay == target && !away ? nil : target
        performanceDisplay = nil
        diskMap = nil
        commandDisplay = nil
        if enabled, let d = displays.first(where: { $0.id == target }), let id = workspaces[target]?.focus {
            workspaces[target]?.reveal(id, viewportWidth: viewport(d).width)
        }
        apply()
    }
    func toggleCommands(_ displayID: String? = nil) {
        performanceDisplay = nil
        diskMap = nil
        guideDisplay = nil
        let d = displayID ?? activeDisplay
        commandDisplay = commandDisplay == d ? nil : d
        if let display = displays.first(where: { $0.id == d }), let id = workspaces[d]?.focus {
            workspaces[d]?.reveal(id, viewportWidth: viewport(display).width)
        }
        apply()
    }
}
