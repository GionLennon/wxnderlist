import Foundation
import Testing
@testable import WxCore

/// A comment that @mentions you shows in Activity as "mentioned you", not "commented".
struct MentionActivityTests {
    @Test func aCommentThatMentionsMeIsMentionedOthersAreCommented() throws {
        let store = try Store(path: nil)
        try store.setMeta("user_id", "john")
        try store.write { db in
            try ListRecord(id: "l1", revision: 1, title: "Trip", position: "a0").insert(db)
            try MembershipRecord(id: "m1", revision: 1, userID: "john", listID: "l1", role: "editor", canInvite: false, status: "accepted", invitedByID: nil, sidebarPosition: "a0", privateFolderID: nil).insert(db)
            try UserRecord(id: "john", revision: 1, rootID: nil, name: "John Smith", email: "john@x", avatarKey: nil, kind: "person", ownerID: nil).insert(db)
            try UserRecord(id: "ann", revision: 1, rootID: nil, name: "Ann", email: "ann@x", avatarKey: nil, kind: "person", ownerID: nil).insert(db)
            try TaskRecord(id: "t1", revision: 1, listID: "l1", title: "Pack", position: "a0", completed: true).insert(db)
            let now = Date()
            try CommentRecord(id: UUIDv7.generate(now: now), revision: 1, taskID: "t1", listID: "l1", authorID: "ann", text: "socks?", editedAt: nil).insert(db)
            try CommentRecord(id: UUIDv7.generate(now: now.addingTimeInterval(1)), revision: 1, taskID: "t1", listID: "l1", authorID: "ann", text: "@john, can you bring the tent?", editedAt: nil).insert(db)
        }

        let kinds = try store.activity().filter { $0.taskID == "t1" && $0.kind != .created }.map(\.kind)
        #expect(kinds == [.mentioned, .commented])
        // Each says its to-do is done now and has two comments (the activity shows the box and "2 comments").
        let comments = try store.activity().filter { $0.taskID == "t1" && $0.kind != .created }
        #expect(comments.allSatisfy { $0.taskDone && $0.taskComments == 2 })
    }
}
