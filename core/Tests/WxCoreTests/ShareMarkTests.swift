import Foundation
import Testing
@testable import WxCore

/// The sidebar's shared mark, read from the store: fixtures/share_mark.json, shared with the server.
struct ShareMarkTests {
    struct File: Decodable { var cases: [Case] }
    struct Case: Decodable { var name: String; var folder: Bool; var members: [Member]; var mark: String? }
    struct Member: Decodable { var user: String; var kind: String?; var status: String? }

    @Test func marksMatchTheFixture() throws {
        for c in try Fixtures.load("share_mark.json", as: File.self).cases {
            let store = try Store()
            try store.write { db in
                try db.execute(sql: "INSERT INTO meta (key, value) VALUES ('user_id', 'me')")
                for (i, m) in c.members.enumerated() {
                    // No kind: their user row hasn't synced yet.
                    if let kind = m.kind {
                        try UserRecord(id: m.user, revision: 1, rootID: nil, name: m.user, email: "", avatarKey: nil, kind: kind, ownerID: nil).insert(db)
                    }
                    let role = i == 0 ? "owner" : "editor", status = m.status ?? "accepted"
                    if c.folder {
                        try FolderMembershipRecord(id: "m\(i)", revision: 1, userID: m.user, sharedFolderID: "x", role: role, canInvite: false, status: status, invitedByID: nil, sidebarPosition: "a0").insert(db)
                    } else {
                        try MembershipRecord(id: "m\(i)", revision: 1, userID: m.user, listID: "x", role: role, canInvite: false, status: status, invitedByID: nil, sidebarPosition: "a0", privateFolderID: nil).insert(db)
                    }
                }
            }
            #expect(try store.shareMarks()["x"]?.rawValue == c.mark, "\(c.name)")
        }
    }

    @Test func everyMarkHasItsOwnDrawing() {
        let marks: [ShareMark] = [.people, .agents, .both]
        #expect(Set(marks.compactMap { WxIcon.asset($0.symbol, side: 16) }).count == 3)
    }
}
