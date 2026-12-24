import AppKit
import ApplicationServices
import KolomCore

/// Alerts and dialogs. They are no columns, but must not disappear behind them.
extension AccessibilityBridge {
    enum AlertResult { case notAnAlert, unknown, waiting, broughtForward }
    func isAlert(_ element: AXUIElement) -> Bool {
        let subrole = value(element, kAXSubroleAttribute) as? String
        return subrole == kAXDialogSubrole || subrole == kAXSystemDialogSubrole || isModal(element)
    }
    func isModal(_ element: AXUIElement) -> Bool { (value(element, kAXModalAttribute) as? Bool) == true }
    /// An app's open alerts, front to back.
    func alerts(of pid: pid_t) -> [AXUIElement] {
        appWindows(pid).filter { isAlert($0) && (value($0, kAXMinimizedAttribute) as? Bool) != true }
    }
    private func appWindows(_ pid: pid_t) -> [AXUIElement] {
        let ax = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(ax, 0.5)
        return value(ax, kAXWindowsAttribute) as? [AXUIElement] ?? []
    }
    /// Puts an alert that opened behind other windows in front. macOS only lets the app in
    /// front show windows there, so its app comes forward, unless the user is typing: the
    /// next key would answer the alert. Asks the app away from the main thread.
    func bringForward(_ shown: ShownWindow, typing: Bool, done: @escaping (AlertResult) -> Void) {
        perform(app: shown.pid) { [weak self] in
            guard let self else { return }
            func finish(_ result: AlertResult) { DispatchQueue.main.async { done(result) } }
            guard let window = self.appWindows(shown.pid).first(where: { element in
                self.frame(element).map {
                    abs($0.minX - shown.frame.minX) < 3 && abs($0.minY - shown.frame.minY) < 3
                        && abs($0.width - shown.frame.width) < 3 && abs($0.height - shown.frame.height) < 3
                } ?? false
            }) else { return finish(.unknown) }
            guard self.isAlert(window) else { return finish(.notAnAlert) }
            guard !typing else { return finish(.waiting) }
            NSRunningApplication(processIdentifier: shown.pid)?.activate(options: [.activateIgnoringOtherApps])
            AXUIElementPerformAction(window, kAXRaiseAction as CFString)
            finish(.broughtForward)
        }
    }
}
