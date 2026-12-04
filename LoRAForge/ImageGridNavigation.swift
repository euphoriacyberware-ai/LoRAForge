import Foundation

/// The modifier keys held when a thumbnail is clicked.
nonisolated struct ImageClickModifiers: Equatable, Sendable {
    var command = false
    var shift = false
}

/// The Dataset Builder's visible images as rows (one per entry) for keyboard navigation and
/// shift-click ranges. Built from what is on screen: filtered entries, with images filtered by
/// rank visibility; entries with no visible images are left out.
nonisolated struct ImageGrid: Equatable, Sendable {
    enum Direction: Sendable { case left, right, up, down }

    struct Row: Equatable, Sendable {
        var entryID: UUID
        var imageIDs: [UUID]
    }

    let rows: [Row]

    init(rows: [Row]) {
        self.rows = rows.filter { !$0.imageIDs.isEmpty }
    }

    init(entries: [EntryDocument], visibleRanks: Set<ImageRank>) {
        self.init(rows: entries.map { entry in
            Row(entryID: entry.id, imageIDs: entry.images.filter { visibleRanks.contains($0.rank) }.map(\.id))
        })
    }

    /// Every visible image in reading order: along each entry, then down through the entries.
    var ordered: [UUID] { rows.flatMap(\.imageIDs) }

    var first: UUID? { rows.first?.imageIDs.first }

    /// Row and column of an image, if it is visible.
    func position(of id: UUID) -> (row: Int, column: Int)? {
        for (r, row) in rows.enumerated() {
            if let c = row.imageIDs.firstIndex(of: id) { return (r, c) }
        }
        return nil
    }

    func entryID(of id: UUID) -> UUID? {
        position(of: id).map { rows[$0.row].entryID }
    }

    /// The rectangle with `anchor` and `id` at opposite corners: the same columns across every
    /// entry from one to the other, inclusive, in reading order. An entry shorter than the
    /// rectangle contributes only the columns it has. Empty when either is not visible.
    func range(from anchor: UUID, to id: UUID) -> [UUID] {
        guard let a = position(of: anchor), let b = position(of: id) else { return [] }
        let columns = min(a.column, b.column)...max(a.column, b.column)
        return rows[min(a.row, b.row)...max(a.row, b.row)].flatMap { row in
            columns.compactMap { row.imageIDs.indices.contains($0) ? row.imageIDs[$0] : nil }
        }
    }

    /// The image one step from `id`, following the Image Viewer's rules: left and right stay
    /// within the entry and stop at its ends; up and down move to the neighbouring entry,
    /// keeping the column clamped to that entry's length. Nil when there is nowhere to go.
    func moved(_ id: UUID, _ direction: Direction) -> UUID? {
        guard let (r, c) = position(of: id) else { return nil }
        let row = rows[r].imageIDs
        switch direction {
        case .left: return c > 0 ? row[c - 1] : nil
        case .right: return c + 1 < row.count ? row[c + 1] : nil
        case .up, .down:
            let target = direction == .up ? r - 1 : r + 1
            guard rows.indices.contains(target) else { return nil }
            let images = rows[target].imageIDs
            return images[min(c, images.count - 1)]
        }
    }
}
