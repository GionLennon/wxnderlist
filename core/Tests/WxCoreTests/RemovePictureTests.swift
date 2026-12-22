import Foundation
import Testing
@testable import WxCore

/// Removing your picture leaves none, and the server is told so (null, not a missing key).
struct RemovePictureTests {
    @Test func removingItSendsNull() async throws {
        let store = try Store()
        let me = UserRecord(id: "me", revision: 3, name: "Ann Avery", email: "ann@example.com", avatarKey: "avatars/me/1")
        try store.write { try me.insert($0) }
        let engine = try SyncEngine(store: store, transport: NoServer(), userID: "me")

        try await engine.removeAvatar()

        let after = try #require(try store.fetch(UserRecord.self, id: "me"))
        #expect(after.avatarKey == nil)
        #expect(after.name == "Ann Avery")
        #expect(try after.json()["avatar_key"] == .null)
    }
}
