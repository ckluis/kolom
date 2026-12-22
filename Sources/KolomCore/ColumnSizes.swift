import Foundation

/// Column widths that fill a screen exactly together, gaps included: two halves, a
/// third beside two thirds, and quarters where the screen is wide enough for them.
public enum ColumnShare: String, CaseIterable {
    case quarter = "Quarter", third = "Third", half = "Half", twoThirds = "TwoThirds"
    case threeQuarters = "ThreeQuarters", full = "Full"
    public var label: String {
        switch self {
        case .quarter: "One quarter"
        case .third: "One third"
        case .half: "Half"
        case .twoThirds: "Two thirds"
        case .threeQuarters: "Three quarters"
        case .full: "Whole screen"
        }
    }
    /// How many parts of how many.
    private var parts: (Double, Double) {
        switch self {
        case .quarter: (1, 4)
        case .third: (1, 3)
        case .half: (1, 2)
        case .twoThirds: (2, 3)
        case .threeQuarters: (3, 4)
        case .full: (1, 1)
        }
    }
    public func width(viewport: Double, gap: Double = StripGap.width) -> Double {
        let (taken, of) = parts
        let one = (viewport - (of - 1) * gap) / of
        return max(260, taken * one + (taken - 1) * gap)
    }
    /// Those worth offering on this screen, narrowest first. A share of a small screen
    /// too narrow to use is left out; quarters need a wide one.
    public static func offered(viewport: Double, gap: Double = StripGap.width) -> [ColumnShare] {
        let quarters = quarter.width(viewport: viewport, gap: gap) >= 420
        return allCases.filter { share in
            if share == .quarter || share == .threeQuarters { return quarters }
            return share == .full || share.width(viewport: viewport, gap: gap) >= 300
        }
    }
}

public enum ColumnResize: Equatable {
    case narrower, wider
    case share(ColumnShare)
}

extension Workspace {
    /// Moves a column's edge to the next stop, or straight to a share of the screen. The
    /// width the user last dragged is one of the stops, so stepping past it and back
    /// returns to it. Returns false when there is nothing further that way.
    @discardableResult public mutating func resizeColumn(
        _ id: String, _ resize: ColumnResize, viewportWidth: Double, gap: Double = StripGap.width
    ) -> Bool {
        guard viewportWidth.isFinite, viewportWidth > 0, let c = columnIndex(id) else { return false }
        let now = columns[c].width
        let shares = ColumnShare.offered(viewport: viewportWidth, gap: gap).map { $0.width(viewport: viewportWidth, gap: gap) }
        func isShare(_ width: Double) -> Bool { shares.contains { abs($0 - width) <= 4 } }
        // A width nobody dragged (a new window's) is kept too, rather than lost on the first step.
        let own = columns[c].ownWidth ?? now
        let target: Double
        switch resize {
        case .share(let share): target = share.width(viewport: viewportWidth, gap: gap)
        case .narrower, .wider:
            let stops = (isShare(own) || own > viewportWidth ? shares : shares + [own]).sorted()
            let next = resize == .wider ? stops.first { $0 > now + 4 } : stops.last { $0 < now - 4 }
            guard let next else { return false }
            target = next
        }
        guard abs(target - now) > 0.5 else { return false }
        setWidth(id, target)
        let group = columns[c].gridID
        for i in columns.indices where i == c || (group != nil && columns[i].gridID == group) {
            columns[i].ownWidth = isShare(own) ? nil : own
        }
        return true
    }

    /// Where a new window's column goes: right after the column in use. If the user has
    /// swiped that one out of view, after the column nearest the middle of what they are
    /// looking at; at the desktop, at the end. A grid is never split.
    public func openingIndex(viewportWidth: Double, gap: Double = StripGap.width) -> Int {
        var x = -offset
        var visible: [Double] = []
        var distance: [Double] = []
        for column in columns {
            visible.append(min(x + column.width, viewportWidth) - max(x, 0))
            distance.append(abs(x + column.width / 2 - viewportWidth / 2))
            x += column.width + gap
        }
        func isInView(_ i: Int) -> Bool { visible[i] >= min(120, columns[i].width / 2) }
        var index: Int
        if let used = focus.flatMap({ columnIndex($0) }), isInView(used) {
            index = used
        } else if let seen = columns.indices.filter(isInView).min(by: { distance[$0] < distance[$1] }) {
            index = seen
        } else {
            return columns.count
        }
        if let group = columns[index].gridID {
            while index + 1 < columns.count, columns[index + 1].gridID == group { index += 1 }
        }
        return index + 1
    }
}
