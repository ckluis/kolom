import AppKit
import ApplicationServices
import KolomCore

/// Windows drawn somewhere else than their app says they are.
extension AccessibilityBridge {
    /// Moves a window a little away and back, behind the app's other moves. An app does not
    /// pass on a move to the place it already believes the window has.
    func nudge(_ element: AXUIElement, of pid: pid_t, at frame: CGRect) {
        perform(app: pid) {
            func place(_ origin: CGPoint) {
                var origin = origin
                guard let value = AXValueCreate(.cgPoint, &origin) else { return }
                AXUIElementSetAttributeValue(element, kAXPositionAttribute as CFString, value)
            }
            place(CGPoint(x: frame.minX - 8, y: frame.minY))
            Thread.sleep(forTimeInterval: 0.05)
            place(frame.origin)
        }
    }
}
