import Foundation

/// The space between windows, and between them and the edges of the screen.
public enum StripGap: Double, CaseIterable {
    case narrow = 8, standard = 16, wide = 24
    /// The one in use. Set on the main thread, where strips are laid out.
    public private(set) static var width = StripGap.standard.rawValue
    public static var current: StripGap { StripGap(rawValue: width) ?? .standard }
    public static func use(_ gap: StripGap) { width = gap.rawValue }
    public var name: String {
        switch self {
        case .narrow: "Narrow"
        case .standard: "Standard"
        case .wide: "Wide"
        }
    }
}

extension Workspace {
    /// Keeps every column's share of the screen when the gaps change, so that two halves
    /// still fill it exactly, and keeps the first column in view where it is.
    public mutating func regap(from old: Double, to new: Double, viewport before: Double, newViewport after: Double) {
        guard old != new, before + old > 0 else { return }
        let scale = (after + new) / (before + old)
        func resized(_ width: Double) -> Double { max(260, (width + old) * scale - new) }
        for i in columns.indices {
            columns[i].width = resized(columns[i].width)
            columns[i].ownWidth = columns[i].ownWidth.map(resized)
        }
        offset *= scale
    }
}

extension SpaceStrips {
    /// The strips of Spaces not shown, changed the same way as those on screen.
    public mutating func regapWaiting(_ change: (String, inout Workspace) -> Void) {
        for display in stashed.keys {
            for space in stashed[display]!.keys { change(display, &stashed[display]![space]!) }
        }
    }
}
