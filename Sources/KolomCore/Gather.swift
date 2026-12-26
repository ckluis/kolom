import Foundation

extension Workspace {
    /// Puts these windows next to each other where the first of them is, sharing the
    /// screen, or in one column (three at most, then the next). Windows from elsewhere are
    /// added. What was in between keeps its order after them.
    public mutating func gather(_ ids: [String], stacked: Bool, viewportWidth: Double, gap: Double = StripGap.width) {
        guard let first = ids.first else { return }
        let wanted = Set(ids)
        let place = columns.firstIndex { $0.tiles.contains { wanted.contains($0.id) } } ?? columns.count
        // Columns before that place hold none of them, so it stays right.
        for i in columns.indices { columns[i].tiles.removeAll { wanted.contains($0.id) } }
        let groups = stacked ? stride(from: 0, to: ids.count, by: 3).map { Array(ids[$0..<min($0 + 3, ids.count)]) } : ids.map { [$0] }
        // As many as fit at a width worth reading; the rest are a scroll away.
        let fitting = max(1, min(groups.count, Int((viewportWidth + gap) / (400 + gap))))
        let share = stacked && groups.count == 1 ? 2 : fitting
        let width = max(260, (viewportWidth + gap) / Double(share) - gap)
        columns.insert(contentsOf: groups.map { Column(width: width, tiles: $0.map { Tile($0) }) }, at: place)
        columns.removeAll { $0.tiles.isEmpty }
        focus = first
    }
    /// Every app's windows together, in the order the apps come now, at half the screen
    /// each, or a third on a wide one. Grids stay as they are, and so do stacks of one app.
    public mutating func tidy(app: (String) -> String, viewportWidth: Double, gap: Double = StripGap.width) {
        let share = viewportWidth > 2400 ? 3.0 : 2.0
        let width = max(260, (viewportWidth + gap) / share - gap)
        var groups: [(app: String, columns: [Column])] = []
        func add(_ column: Column, _ name: String) {
            if let i = groups.firstIndex(where: { $0.app == name }) { groups[i].columns.append(column) } else { groups.append((name, [column])) }
        }
        for column in columns {
            if let grid = column.gridID { add(column, "grid \(grid)"); continue }
            let apps = Set(column.tiles.map { app($0.id) })
            if apps.count == 1 {
                var column = column
                column.width = width
                add(column, apps.first!)
            } else {
                for tile in column.tiles { add(Column(width: width, tiles: [Tile(tile.id)]), app(tile.id)) }
            }
        }
        columns = groups.flatMap(\.columns)
    }
}
