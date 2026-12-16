import Foundation
import Testing
@testable import WxCore

@Suite struct BackupTests {
    @Test func restoredCountsFromTheReply() throws {
        let reply = try JSONDecoder().decode(JSONValue.self, from: Data(#"{"restored":{"lists":2,"tasks":5,"subtasks":1,"notes":3,"comments":0,"files":4}}"#.utf8))
        let r = Backup.Restored(reply)
        #expect(r == Backup.Restored(lists: 2, tasks: 5, subtasks: 1, notes: 3, comments: 0, files: 4))
        #expect(r.summary == "Restored 2 lists, 5 to-dos, 3 notes, 0 comments and 4 files.")
        #expect(Backup.Restored(.null) == Backup.Restored())
        // What was left out is said, not only counted.
        let partly = Backup.Restored(["restored": ["lists": 1, "note": "Left out: 2 files."]])
        #expect(partly.summary.hasSuffix("0 files. Left out: 2 files."))
    }

    @Test func aBackupThatMissesFilesSaysSo() {
        #expect(Backup.Saved(bytes: 10, missingFiles: 0).warning == nil)
        #expect(Backup.Saved(bytes: 10, missingFiles: 1).warning?.contains("1 of its files") == true)
    }

    @Test func requestsGoToTheBackupRoute() {
        let request = Backup.request(URL(string: "https://wx.example.com")!, "abc", "POST")
        #expect(request.url?.absoluteString == "https://wx.example.com/api/backup")
        #expect(request.httpMethod == "POST")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer abc")
    }

    @Test func fileNameIsDatedWxbackup() {
        let name = Backup.fileName()
        #expect(name.hasPrefix("wxnderlist-"))
        #expect(name.hasSuffix(".wxbackup"))
    }
}

@Suite struct ImportSourceTests {
    @Test func theSameChoicesEverywhere() {
        #expect(ImportSource.all.map(\.id) == ["wxnderlist", "todoist", "ticktick", "things", "wunderlist"])
        #expect(ImportSource.all.filter(\.multiple).map(\.id) == ["todoist"])
        #expect(ImportSource.all[0].fileExtensions.contains("wxbackup"))
    }

    @Test func resultsInPlainWords() {
        #expect(ImportResult.imported(lists: 1, tasks: 1).summary == "Imported 1 list and 1 to-do.")
        #expect(ImportResult.imported(lists: 3, tasks: 0).summary == "Imported 3 lists and 0 to-dos.")
        #expect(ImportResult.restored(Backup.Restored(lists: 1)).summary == "Restored 1 lists, 0 to-dos, 0 notes, 0 comments and 0 files.")
    }
}

@Suite(.enabled(if: serverURL != nil), .serialized)
struct StopSharingAndCodeIntegrationTests {
    @Test func stopSharingRemovesEveryoneElseAndTheLink() async throws {
        let ann = try await Device.signIn("ann")
        let bob = try await Device.signIn("bob")
        let list = try await ann.engine.createList(title: "Trip")
        try await ann.engine.sync()
        let link = try #require(try await ann.engine.makeInviteLink(.list(list.id)))
        _ = try await bob.engine.join(inviteLink: link.url)
        try await ann.engine.sync()
        #expect(try ann.store.memberships(ofList: list.id).count == 2)

        try await ann.engine.stopSharing(.list(list.id))
        try await ann.engine.sync()
        #expect(try ann.store.memberships(ofList: list.id).map(\.userID) == [ann.engine.userID])
        #expect(try await ann.engine.inviteLink(.list(list.id)) == nil)
    }

    /// Before a sign-in link switches accounts: every change reaches the server, or it says not.
    @Test func everythingIsSentBeforeSwitching() async throws {
        let session = try await DevAuth.signIn(baseURL: serverURL!, email: "ann-\(UUIDv7.generate())@example.com", name: "ann")
        let ann = try await Device.with(session)
        try await ann.engine.sync()
        let coordinator = SyncCoordinator(engine: ann.engine, transport: ann.transport, watchNetwork: false)
        let list = try await ann.engine.createList(title: "Packing")
        for title in ["Socks", "Tent"] { _ = try await ann.engine.createTask(listID: list.id, title: title) }
        #expect(try ann.store.hasPending())
        #expect(await coordinator.sendEverything())
        #expect(try !ann.store.hasPending())
        let other = try await Device.with(session)
        try await other.engine.sync()
        #expect(try other.store.tasks(inList: list.id).map(\.title).sorted() == ["Socks", "Tent"])

        // Signed out from elsewhere: nothing can be sent, and it says so.
        _ = try await ann.engine.createList(title: "Not sent")
        try await EmailAuth.signOut(baseURL: serverURL!, token: session.token)
        #expect(await coordinator.sendEverything() == false)
    }

    /// Settings ▸ Add a Device, then what the other device does with the link.
    @Test func aLinkAndACodeForAnotherDevice() async throws {
        let ann = try await Device.signIn("ann")
        try await ann.engine.sync()
        let new = try await ann.engine.addDevice()
        #expect(new.code.count == 6)
        let text = try #require(new.link)
        let link = try #require(SignInLink(text))
        let email = try #require(try ann.store.me()).email
        #expect(try await EmailAuth.email(of: link) == email)
        let signedIn = try await EmailAuth.signIn(with: link, device: "Ann's iPad")
        #expect(signedIn.session.userID == ann.engine.userID)
        #expect(signedIn.email == email && !signedIn.newAccount)
        #expect(try await ann.engine.devices().contains { $0.name == "Ann's iPad" })
        // Once, and the code went with it.
        await #expect(throws: ApiError.self) { try await EmailAuth.signIn(with: link, device: "Again") }
        await #expect(throws: ApiError.self) { try await EmailAuth.verify(baseURL: link.url, email: email, code: new.code) }
    }
}
