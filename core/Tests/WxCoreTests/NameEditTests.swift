import Foundation
import Testing
@testable import WxCore

/// Naming in place writes only to what the field was opened for, not to the list shown
/// when editing ended.
struct NameEditTests {
    @Test func aChangedNameIsWrittenToWhatWasBeingNamed() {
        let edit = NameEdit(id: "new-list", original: "New List")
        #expect(edit.rename(to: "📄 Pages") == "📄 Pages")
        #expect(edit.id == "new-list")
    }

    @Test func emptyUnchangedOrCancelledWritesNothing() {
        let edit = NameEdit(id: "a", original: "Groceries")
        #expect(edit.rename(to: "Groceries") == nil)
        #expect(edit.rename(to: "  Groceries \n") == nil)
        #expect(edit.rename(to: "   ") == nil)
        #expect(edit.rename(to: "Food", cancelled: true) == nil)
        #expect(edit.rename(to: " Food ") == "Food")
    }

    @Test func itBelongsOnlyWhereItWasOpened() {
        let edit = NameEdit(id: "new-list", original: "New List")
        #expect(edit.belongs(to: "new-list"))
        // Back to Work (or a smart list, or nothing): the edit doesn't belong there.
        #expect(!edit.belongs(to: "work"))
        #expect(!edit.belongs(to: nil))
    }

    /// The reported sequence, as the Mac's title runs it: the edit taken at focus decides the id,
    /// not the selection when editing ends.
    @Test func theSelectionMovingDoesNotMoveTheRename() {
        var selected = "new-list"
        let edit = NameEdit(id: selected, original: "New List")
        selected = "work"
        let write = edit.rename(to: "📄 Pages").map { (edit.id, $0) }
        #expect(write?.0 == "new-list" && write?.1 == "📄 Pages")
        #expect(!edit.belongs(to: selected))
    }
}
