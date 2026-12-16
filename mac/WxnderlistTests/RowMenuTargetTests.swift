import Testing
import WxCore
@testable import Wxnderlist

/// What a right-click's row menu acts on: it never opens the detail when it's closed.
@MainActor @Suite struct RowMenuTargetTests {
    @Test func nothingSelectedActsOnTheClickedRowAlone() {
        // No detail open: the clicked row, ringed and not selected (so the detail stays closed).
        #expect(RowMenuTarget.of(clicked: "a", selection: []) == RowMenuTarget(ids: ["a"], selects: false, ring: "a"))
    }

    @Test func severalSelectedIsADetailClosedToo() {
        // The detail shows only for one to-do: a row outside a multiple selection is acted on alone.
        #expect(RowMenuTarget.of(clicked: "c", selection: ["a", "b"]) == RowMenuTarget(ids: ["c"], selects: false, ring: "c"))
    }

    @Test func aRowInTheSelectionActsOnTheSelection() {
        #expect(RowMenuTarget.of(clicked: "b", selection: ["a", "b"]) == RowMenuTarget(ids: ["a", "b"], selects: false, ring: nil))
        #expect(RowMenuTarget.of(clicked: "a", selection: ["a"]) == RowMenuTarget(ids: ["a"], selects: false, ring: nil))
    }

    @Test func anotherRowWithTheDetailOpenSelectsIt() {
        // The detail is open already: it switches to the clicked row, as a click would.
        #expect(RowMenuTarget.of(clicked: "c", selection: ["a"]) == RowMenuTarget(ids: ["c"], selects: true, ring: nil))
    }

    @Test func notOnARowActsOnTheSelection() {
        #expect(RowMenuTarget.of(clicked: nil, selection: ["a"]) == RowMenuTarget(ids: ["a"], selects: false, ring: nil))
        #expect(RowMenuTarget.of(clicked: nil, selection: []) == RowMenuTarget(ids: [], selects: false, ring: nil))
    }

    @Test func deleteSaysHowManyAndWhat() {
        // One: the web's and the iPhone's word, whatever kind of item it is.
        #expect(RowMenuTarget.deleteTitle(kinds: [.todo]) == "Delete")
        #expect(RowMenuTarget.deleteTitle(kinds: [.page]) == "Delete")
        #expect(RowMenuTarget.deleteTitle(kinds: [.todo, .todo, .todo]) == "Delete 3 To-Dos")
        #expect(RowMenuTarget.deleteTitle(kinds: [.todo, .link]) == "Delete 2 Items")
    }
}
