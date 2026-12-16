import Testing
@testable import WxCore

/// The ⋯ menu's items (the list menu spec): the same on the Mac and the iPhone.
@Suite struct ListMenuTests {
    func titles(_ subject: ListMenu.Subject) -> [[String]] { ListMenu.sections(subject).map { $0.map(\.title) } }

    @Test func aListOfMyOwnHasEverySection() {
        #expect(titles(.list(inbox: false, leaving: .delete)) == [["Group By", "Sort By"], ["Show History", "Share…"], ["Copy as Text", "Share as Text…"], ["Delete List…"]])
    }

    @Test func theInboxHasNoHistoryShareOrDelete() {
        #expect(titles(.list(inbox: true, leaving: nil)) == [["Group By", "Sort By"], ["Copy as Text", "Share as Text…"]])
        // Its owner's ListLeaving is .delete, but the Inbox stays.
        #expect(titles(.list(inbox: true, leaving: .delete)) == [["Group By", "Sort By"], ["Copy as Text", "Share as Text…"]])
    }

    @Test func leavingSaysWhatItLeaves() {
        #expect(titles(.list(inbox: false, leaving: .leaveList(membershipID: "m"))).last == ["Leave List…"])
        #expect(titles(.list(inbox: false, leaving: .leaveFolder(membershipID: "m", folderID: "f"))).last == ["Leave Folder…"])
        // Nothing to delete or leave: no last section, so no separator before it.
        #expect(titles(.list(inbox: false, leaving: nil)).count == 3)
        #expect(ListMenu.Item.leave(.delete).destructive && !ListMenu.Item.share.destructive)
        #expect(ListMenu.Item.leave(.delete).symbol == "trash" && ListMenu.Item.leave(.leaveList(membershipID: "m")).symbol == "rectangle.portrait.and.arrow.right")
    }

    @Test func smartListsOfferGroupByAlone() {
        #expect(titles(.smart(.starred)) == [["Group By"]])
        #expect(titles(.smart(.agents)) == [["Group By"]])
        // Completed has nothing to group by: no ⋯.
        #expect(titles(.smart(.completed)) == [])
    }

    @Test func sortChoices() {
        #expect(ListMenu.sortChoices(inbox: false).map(\.title) == ["Shared Order", "Alphabetically", "Newest First", "My Own Order"])
        #expect(ListMenu.sortChoices(inbox: true).map(\.title) == ["Manual Order", "Alphabetically", "Newest First"])
        #expect(ListMenu.checkedSort(nil, inbox: false) == "shared")
        #expect(ListMenu.checkedSort("manual", inbox: true) == "shared")
        #expect(ListMenu.checkedSort("manual", inbox: false) == "manual")
    }
}
