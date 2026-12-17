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

    /// Dropping a to-do on a person's or an agent's section assigns it only to someone on its
    /// list: an agent that isn't on it has to be added first (nothing is shared by accident).
    @Test func aDropAssignsOnlySomeoneOnTheList() throws {
        let store = try Store()
        try store.write { db in
            try db.execute(sql: "INSERT INTO meta (key, value) VALUES ('user_id', 'me')")
            try ListRecord(id: "l1", revision: 1, title: "Home").insert(db)
            for (i, user) in ["me", "claude"].enumerated() {
                try MembershipRecord(id: "m\(i)", revision: 1, userID: user, listID: "l1", role: i == 0 ? "owner" : "editor", canInvite: i == 0, status: "accepted", invitedByID: nil, sidebarPosition: "a0", privateFolderID: nil).insert(db)
            }
            try TaskRecord(id: "t1", revision: 1, listID: "l1", title: "Plan", position: "a0").insert(db)
        }
        let task = try #require(try store.fetch(TaskRecord.self, id: "t1"))
        #expect(try store.groupDrop([(task: task, from: "agent")], on: "agent:claude", by: .agent).map(\.id) == ["t1"])
        #expect(try store.groupDrop([(task: task, from: "agent")], on: "agent:yarrow", by: .agent).isEmpty)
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
