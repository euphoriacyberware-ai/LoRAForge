import Testing
import SwiftUI
@testable import LoRAForge

struct EntryReorderTests {

    private func moved(_ from: Int, _ target: Int, _ edge: EntryReorder.Edge) -> [String]? {
        guard let to = EntryReorder.destination(moving: from, to: target, edge: edge) else { return nil }
        var items = ["a", "b", "c", "d", "e"]
        items.move(fromOffsets: IndexSet(integer: from), toOffset: to)
        return items
    }

    @Test func movingDown() {
        #expect(moved(0, 2, .before) == ["b", "a", "c", "d", "e"])
        #expect(moved(0, 2, .after) == ["b", "c", "a", "d", "e"])
        #expect(moved(1, 4, .after) == ["a", "c", "d", "e", "b"])
    }

    @Test func movingUp() {
        #expect(moved(3, 1, .before) == ["a", "d", "b", "c", "e"])
        #expect(moved(3, 1, .after) == ["a", "b", "d", "c", "e"])
        #expect(moved(4, 0, .before) == ["e", "a", "b", "c", "d"])
    }

    @Test func dropsThatChangeNothing() {
        #expect(moved(2, 2, .before) == nil)
        #expect(moved(2, 2, .after) == nil)
        #expect(moved(2, 1, .after) == nil)   // just after the entry above
        #expect(moved(2, 3, .before) == nil)  // just before the entry below
        #expect(moved(0, 0, .before) == nil)
        #expect(moved(4, 4, .after) == nil)
    }
}
