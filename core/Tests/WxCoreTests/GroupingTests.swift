import Foundation
import GRDB
import Testing
@testable import WxCore

@Suite struct GroupingTests {
    @Test func smartListsGroupByList() throws {
        let store = try Store()
        let today = Store.localDate()
        try store.write { db in
            try db.execute(sql: "INSERT INTO meta (key, value) VALUES ('user_id', 'me')")
            try ListRecord(id: "l1", revision: 1, title: "Home").insert(db)
            try MembershipRecord(id: "m1", revision: 1, userID: "me", listID: "l1", role: "owner", canInvite: true, status: "accepted", invitedByID: nil, sidebarPosition: "a0", privateFolderID: nil).insert(db)
            for (id, due) in [("late", Store.localDate(addingDays: -2)), ("now", today), ("soon", Store.localDate(addingDays: 2)), ("far", Store.localDate(addingDays: 30))] {
                try TaskRecord(id: id, revision: 1, listID: "l1", title: id, position: "a\(id)", dueDate: due).insert(db)
            }
        }
        #expect(Set(try store.smartList(.today, today: today).map(\.id)) == ["late", "now"])
        #expect(!Store.SmartList.allCases.map(\.rawValue).contains("week"))

        let byList = try store.groupedByList(try store.smartList(.all))
        #expect(byList.count == 1 && byList[0].list.id == "l1" && byList[0].tasks.count == 4)
    }

    /// The assign menus: your own agents join a list's people, but not in a shared folder.
    @Test func assignChoicesLeaveOutAgentsFromElsewhereInASharedFolder() throws {
        let store = try Store()
        try store.write { db in
            try db.execute(sql: "INSERT INTO meta (key, value) VALUES ('user_id', 'me')")
            try ListRecord(id: "l1", revision: 1, title: "Home").insert(db)
            try MembershipRecord(id: "m1", revision: 1, userID: "me", listID: "l1", role: "owner", canInvite: true, status: "accepted", invitedByID: nil, sidebarPosition: "a0", privateFolderID: nil).insert(db)
            try SharedFolderRecord(id: "sf1", revision: 1, title: "Wx", createdByID: "me").insert(db)
            var shared = ListRecord(id: "l2", revision: 1, title: "Collab")
            shared.sharedFolderID = "sf1"
            try shared.insert(db)
            for (i, user) in ["me", "juno", "helper"].enumerated() {
                try FolderMembershipRecord(id: "f\(i)", revision: 1, userID: user, sharedFolderID: "sf1", role: "editor", canInvite: false, status: "accepted", invitedByID: nil, sidebarPosition: "a0").insert(db)
            }
        }
        #expect(try store.assignChoices(inList: "l1", ownAgents: ["claude", "yarrow", "claude"]) == ["me", "claude", "yarrow"])
        // The folder's own agent (helper) stays; mine from elsewhere don't show.
        #expect(Set(try store.assignChoices(inList: "l2", ownAgents: ["claude", "helper"])) == ["me", "juno", "helper"])
    }

    /// A list shared on its own (no folder): its members only, your agents that aren't on it don't show.
    @Test func assignChoicesInASharedListAreItsMembers() throws {
        let store = try Store()
        try store.write { db in
            try db.execute(sql: "INSERT INTO meta (key, value) VALUES ('user_id', 'me')")
            try ListRecord(id: "l3", revision: 1, title: "Work").insert(db)
            for (i, (user, role)) in [("me", "owner"), ("juno", "editor"), ("claude", "editor")].enumerated() {
                try MembershipRecord(id: "w\(i)", revision: 1, userID: user, listID: "l3", role: role, canInvite: role == "owner", status: "accepted", invitedByID: nil, sidebarPosition: "a0", privateFolderID: nil).insert(db)
            }
        }
        // claude is mine and on the list; yarrow and garden are mine but not members.
        #expect(try store.assignChoices(inList: "l3", ownAgents: ["claude", "yarrow", "garden"]) == ["me", "juno", "claude"])
    }

    @Test func sidebarCountsInOneQuery() throws {
        let store = try Store()
        try store.write { db in
            try db.execute(sql: "INSERT INTO meta (key, value) VALUES ('user_id', 'me')")
            for l in ["l1", "l2"] { try ListRecord(id: l, revision: 1, title: l).insert(db) }
            try MembershipRecord(id: "m1", revision: 1, userID: "me", listID: "l1", role: "owner", canInvite: true, status: "accepted", invitedByID: nil, sidebarPosition: "a0", privateFolderID: nil).insert(db)
            try MembershipRecord(id: "m2", revision: 1, userID: "bob", listID: "l1", role: "editor", canInvite: false, status: "accepted", invitedByID: nil, sidebarPosition: "a0", privateFolderID: nil).insert(db)
            try MembershipRecord(id: "m3", revision: 1, userID: "cat", listID: "l1", role: "editor", canInvite: false, status: "pending", invitedByID: nil, sidebarPosition: "a0", privateFolderID: nil).insert(db)
            try TaskRecord(id: "t1", revision: 1, listID: "l1", title: "a", position: "a0").insert(db)
            var done = TaskRecord(id: "t2", revision: 1, listID: "l1", title: "b", position: "a1")
            done.completed = true
            try done.insert(db)
            try TaskRecord(id: "t3", revision: 1, listID: "l2", title: "c", position: "a0").insert(db)
        }
        #expect(try store.openCounts() == ["l1": 1, "l2": 1])
        #expect(try store.memberCounts() == ["l1": 2])
    }
}
