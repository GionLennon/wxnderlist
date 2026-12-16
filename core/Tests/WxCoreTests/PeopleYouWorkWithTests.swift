import Foundation
import Testing
@testable import WxCore

@Suite struct PeopleYouWorkWithTests {
    @Test func coMembersNotInTheTargetByName() throws {
        let store = try Store()
        try store.write { db in
            try db.execute(sql: "INSERT INTO meta (key, value) VALUES ('user_id', 'me')")
            for (id, name) in [("me", "Me"), ("bob", "Bob"), ("cat", "Cat"), ("ann", "Ann")] {
                try UserRecord(id: id, revision: 1, rootID: nil, name: name, email: "\(id)@example.com").insert(db)
            }
            try ListRecord(id: "l1", revision: 1, title: "Trip").insert(db)
            try ListRecord(id: "l2", revision: 1, title: "Home").insert(db)
            func member(_ id: String, _ user: String, _ list: String, _ status: String = "accepted") throws {
                try MembershipRecord(id: id, revision: 1, userID: user, listID: list, role: "editor", canInvite: false, status: status, invitedByID: nil, sidebarPosition: "a0", privateFolderID: nil).insert(db)
            }
            try member("m1", "me", "l1"); try member("m2", "bob", "l1"); try member("m3", "cat", "l1"); try member("m4", "ann", "l1", "pending")
            try member("m5", "me", "l2"); try member("m6", "cat", "l2")
        }
        #expect(try store.peopleYouWorkWith(notIn: .list("l2")).map(\.name) == ["Bob"])
        #expect(try store.peopleYouWorkWith(notIn: .folder("f1")).map(\.name) == ["Bob", "Cat"])
    }
}
