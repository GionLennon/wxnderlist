import Foundation
import Testing
@testable import WxCore

@Suite struct InviteLinkTokenTests {
    @Test func tokensFromLinksOrBare() {
        #expect(InviteLink.token(in: "https://wx.example.com/join/AbC_d-123456789xyz") == "AbC_d-123456789xyz")
        #expect(InviteLink.token(in: "  http://localhost:4000/join/AbC_d-123456789xyz?x=1 ") == "AbC_d-123456789xyz")
        #expect(InviteLink.token(in: "AbC_d-123456789xyz") == "AbC_d-123456789xyz")
        #expect(InviteLink.token(in: "hello there") == nil)
        #expect(InviteLink.token(in: "https://example.com/join/") == nil)
    }
}

@Suite(.enabled(if: serverURL != nil), .serialized)
struct InviteLinkIntegrationTests {
    @Test func listsAndFoldersJoinTheSameWay() async throws {
        let ann = try await Device.signIn("ann")
        let bob = try await Device.signIn("bob")
        let list = try await ann.engine.createList(title: "Trip")
        _ = try await ann.engine.createTask(listID: list.id, title: "Tickets")
        let folder = try await ann.engine.createSharedFolder(title: "Family")
        try await ann.engine.sync()

        let listLink = try #require(try await ann.engine.makeInviteLink(.list(list.id), role: "commenter"))
        let folderLink = try #require(try await ann.engine.makeInviteLink(.folder(folder.id)))
        #expect(try await ann.engine.inviteLink(.list(list.id)) == listLink)
        // Not an owner: can't see it.
        await #expect(throws: ApiError.self) { try await bob.engine.inviteLink(.list(list.id)) }

        #expect(try await bob.engine.join(inviteLink: listLink.url) == .list(list.id))
        #expect(try await bob.engine.join(inviteLink: folderLink.url) == .folder(folder.id))
        #expect(try bob.store.tasks(inList: list.id).map(\.title) == ["Tickets"])
        #expect(try bob.store.myMemberships().first { $0.listID == list.id }?.role == "commenter")
        #expect(try bob.store.myFolderMemberships().contains { $0.sharedFolderID == folder.id && $0.isAccepted })

        // Turned off: the old link no longer works.
        try await ann.engine.turnOffInviteLink(listLink.id)
        let cat = try await Device.signIn("cat")
        await #expect(throws: ApiError.self) { try await cat.engine.join(inviteLink: listLink.url) }
    }
}
