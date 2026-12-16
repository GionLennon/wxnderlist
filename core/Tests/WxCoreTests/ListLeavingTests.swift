import Testing
@testable import WxCore

/// "Leave List" on a list in someone's shared folder did nothing: the person had the
/// list through the folder, with no membership of their own on it to remove.
@Suite struct ListLeavingTests {
    let me = "me"
    func m(_ id: String, _ user: String, _ role: String = "editor") -> ListLeaving.Member { .init(id: id, userID: user, role: role) }

    @Test func aListInSomeoneElsesSharedFolderLeavesTheFolder() {
        let choice = ListLeaving.choice(me: me, listMembers: [m("lm1", "ann", "owner")], folderID: "f1",
                                        folderMembers: [m("fm1", "ann", "owner"), m("fm2", me)])
        #expect(choice == .leaveFolder(membershipID: "fm2", folderID: "f1"))
    }

    @Test func onTheListMyselfILeaveTheList() {
        #expect(ListLeaving.choice(me: me, listMembers: [m("lm1", "ann", "owner"), m("lm2", me)], folderID: nil, folderMembers: [])
                == .leaveList(membershipID: "lm2"))
        // In a shared folder too: my own membership on the list is what goes.
        #expect(ListLeaving.choice(me: me, listMembers: [m("lm2", me)], folderID: "f1", folderMembers: [m("fm2", me)])
                == .leaveList(membershipID: "lm2"))
    }

    @Test func ownersDelete() {
        #expect(ListLeaving.choice(me: me, listMembers: [m("lm1", me, "owner")], folderID: nil, folderMembers: []) == .delete)
        #expect(ListLeaving.choice(me: me, listMembers: [m("lm1", "ann", "owner")], folderID: "f1", folderMembers: [m("fm1", me, "owner")]) == .delete)
    }

    @Test func nothingToOfferWithoutAMembership() {
        #expect(ListLeaving.choice(me: me, listMembers: [m("lm1", "ann", "owner")], folderID: nil, folderMembers: []) == nil)
        // A folder membership counts only for the list's own folder.
        #expect(ListLeaving.choice(me: me, listMembers: [], folderID: nil, folderMembers: [m("fm2", me)]) == nil)
    }
}
