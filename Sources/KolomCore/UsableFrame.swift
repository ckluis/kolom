import CoreGraphics

/// The part of a screen Kolom lays windows out in, in AppKit coordinates.
///
/// macOS leaves out the menu bar and the Dock. A Dock that hides itself slides over
/// windows and needs no room, but macOS can go on leaving out its whole height after it
/// has hidden (27.2.1, 2026-12-28: 90 points), so then only the menu bar counts.
public func usableFrame(visible: CGRect, screen: CGRect, dockHides: Bool) -> CGRect {
    guard dockHides else { return visible }
    return CGRect(x: screen.minX, y: screen.minY, width: screen.width, height: visible.maxY - screen.minY)
}
