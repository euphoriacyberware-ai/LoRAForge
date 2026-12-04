import Foundation

/// Where a dragged entry lands relative to the entry under the pointer.
nonisolated enum EntryReorder {
    enum Edge: Equatable, Sendable { case before, after }

    /// The `toOffset` for `Array.move(fromOffsets:toOffset:)` that puts the entry at `from`
    /// just before or after the entry at `target`, or nil when that leaves the order unchanged.
    static func destination(moving from: Int, to target: Int, edge: Edge) -> Int? {
        let insertion = edge == .before ? target : target + 1
        if insertion == from || insertion == from + 1 { return nil }
        return insertion
    }
}
