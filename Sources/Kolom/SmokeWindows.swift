import AppKit

/// `Kolom --smoke-windows <kind>`: windows of another app for the smoke test to act on.
/// Not in the Dock, so a working copy of Kolom beside it leaves them alone.
enum SmokeWindows {
    /// both: a window with an alert in front of it. cover: a window, and its app comes to
    /// the front. alert: an alert of an app that stays behind.
    static func run(_ kind: String) -> Never {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        func open(_ title: String, _ size: NSSize, _ style: NSWindow.StyleMask) -> NSWindow {
            let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: style, backing: .buffered, defer: false)
            window.title = title
            window.animationBehavior = .none
            window.isReleasedWhenClosed = false
            window.center()
            window.makeKeyAndOrderFront(nil)
            return window
        }
        var windows: [NSWindow] = []
        DispatchQueue.main.async {
            if kind == "cover" { app.activate(ignoringOtherApps: true) }
            if kind != "alert" {
                windows.append(open("Kolom smoke window", NSSize(width: 700, height: 500), [.titled, .closable, .resizable]))
            }
            if kind != "cover" {
                let alert = open("Kolom smoke alert", NSSize(width: 360, height: 120), [.titled])
                alert.setAccessibilitySubrole(.dialog)
                windows.append(alert)
            }
        }
        // Never left behind, even if the smoke test is killed.
        DispatchQueue.main.asyncAfter(deadline: .now() + 20) { exit(0) }
        withExtendedLifetime(windows) { app.run() }
        exit(0)
    }
}
