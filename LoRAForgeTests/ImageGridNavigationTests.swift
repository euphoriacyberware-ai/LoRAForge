import Testing
import Foundation
@testable import LoRAForge

@MainActor
struct ImageGridNavigationTests {
    // Three rows: a b c / (empty, dropped) / d e
    let a = UUID(), b = UUID(), c = UUID(), d = UUID(), e = UUID()
    let e1 = UUID(), e2 = UUID(), e3 = UUID()

    var grid: ImageGrid {
        ImageGrid(rows: [
            .init(entryID: e1, imageIDs: [a, b, c]),
            .init(entryID: e2, imageIDs: []),
            .init(entryID: e3, imageIDs: [d, e]),
        ])
    }

    @Test func orderAndFirst() {
        #expect(grid.ordered == [a, b, c, d, e])
        #expect(grid.first == a)
        #expect(grid.rows.count == 2)
        #expect(ImageGrid(rows: []).first == nil)
    }

    @Test func rangesAreRectangles() {
        // Within one entry
        #expect(grid.range(from: a, to: c) == [a, b, c])
        // Straight down: the same column only
        #expect(grid.range(from: a, to: d) == [a, d])
        // Across columns and entries, either direction
        #expect(grid.range(from: b, to: d) == [a, b, d, e])
        #expect(grid.range(from: e, to: a) == [a, b, d, e])
        // A shorter entry contributes only the columns it has
        #expect(grid.range(from: c, to: e) == [b, c, e])
        #expect(grid.range(from: a, to: a) == [a])
        #expect(grid.range(from: a, to: UUID()) == [])
    }

    @Test func leftAndRightStopAtRowEnds() {
        #expect(grid.moved(b, .left) == a)
        #expect(grid.moved(a, .left) == nil)
        #expect(grid.moved(b, .right) == c)
        #expect(grid.moved(c, .right) == nil)
    }

    @Test func upAndDownSkipEmptyEntriesAndClamp() {
        #expect(grid.moved(c, .down) == e)   // column 2 clamps to 1
        #expect(grid.moved(a, .down) == d)
        #expect(grid.moved(e, .up) == b)
        #expect(grid.moved(a, .up) == nil)
        #expect(grid.moved(d, .down) == nil)
    }

    @Test func hiddenRanksAreExcluded() {
        var entry = EntryDocument(name: "E", position: 1)
        let shown = ImageDocument(filename: "1.png", rank: .candidate)
        let hidden = ImageDocument(filename: "2.png", rank: .discarded)
        entry.images = [shown, hidden]
        let grid = ImageGrid(entries: [entry], visibleRanks: [.candidate, .shortlist, .final])
        #expect(grid.ordered == [shown.id])
        #expect(grid.entryID(of: shown.id) == entry.id)
        #expect(grid.position(of: hidden.id) == nil)
    }
}
