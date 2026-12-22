import Foundation

public enum CarryDirection: String, CaseIterable { case left, right, up, down }

extension Workspace {
    /// Moves a window one step from the keyboard. Left and right trade places with the
    /// next column, or take the window out of its stack on that side. Up and down move it
    /// within its stack; a window on its own joins the column to its left (or right, when
    /// that is full or there is none), at the top or the bottom. In a grid, windows trade
    /// places and the grid keeps its shape; at its edge the window leaves it.
    /// Returns false when there is nowhere to go.
    @discardableResult public mutating func carry(_ id: String, _ direction: CarryDirection) -> Bool {
        guard let c = columnIndex(id), let t = columns[c].tiles.firstIndex(where: { $0.id == id }) else { return false }
        switch direction {
        case .left, .right:
            let step = direction == .left ? -1 : 1
            let grid = columns[c].gridID
            if let grid, columns.indices.contains(c + step), columns[c + step].gridID == grid {
                let other = min(t, columns[c + step].tiles.count - 1)
                swapIDs((c, t), (c + step, other))
            } else if columns[c].tiles.count > 1 || grid != nil {
                var column = Column(width: columns[c].width, tiles: [Tile(id)])
                column.ownWidth = columns[c].ownWidth
                columns[c].tiles.remove(at: t)
                columns.insert(column, at: direction == .left ? c : c + 1)
                columns.removeAll { $0.tiles.isEmpty }
            } else {
                guard columns.indices.contains(c + step) else { return false }
                // Over a whole grid, never into it.
                var end = c + step
                if let grid = columns[end].gridID {
                    while columns.indices.contains(end + step), columns[end + step].gridID == grid { end += step }
                }
                let column = columns.remove(at: c)
                columns.insert(column, at: end)
            }
        case .up, .down:
            if columns[c].tiles.count > 1 {
                let other = t + (direction == .up ? -1 : 1)
                guard columns[c].tiles.indices.contains(other) else { return false }
                if columns[c].gridID != nil { swapIDs((c, t), (c, other)) } else { columns[c].tiles.swapAt(t, other) }
            } else {
                guard columns[c].gridID == nil,
                    let host = [c - 1, c + 1].first(where: {
                        columns.indices.contains($0) && columns[$0].tiles.count < (columns[$0].gridRows ?? 3)
                    }), let anchor = direction == .up ? columns[host].tiles.first?.id : columns[host].tiles.last?.id
                else { return false }
                return move(id, to: anchor, placement: direction == .up ? .above : .below)
            }
        }
        focus = id
        return true
    }
    /// Two windows trade places; each place keeps its size.
    private mutating func swapIDs(_ a: (Int, Int), _ b: (Int, Int)) {
        let id = columns[a.0].tiles[a.1].id
        columns[a.0].tiles[a.1].id = columns[b.0].tiles[b.1].id
        columns[b.0].tiles[b.1].id = id
    }
}
