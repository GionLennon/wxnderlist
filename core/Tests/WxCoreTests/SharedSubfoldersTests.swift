import Foundation
import Testing
@testable import WxCore

/// Folders inside a shared folder: the server's rules (`sub_folders_test.exs`) on the phone.
struct SharedSubfoldersTests {
    let subs = [SharedSubfolder(id: "a", title: "Kitchen"), SharedSubfolder(id: "b", title: "Recipes", parentID: "a"),
                SharedSubfolder(id: "c", title: "Garden"), SharedSubfolder(id: "d", title: "Lost", parentID: "gone")]

    @Test func theTree() {
        #expect(subs.children(of: nil).map(\.id) == ["a", "c", "d"])
        #expect(subs.inOrder().map(\.id) == ["a", "b", "c", "d"])
        #expect(subs.path("b") == "Kitchen › Recipes")
        #expect(subs.height("a") == 2)
        #expect(subs.fits(1, in: "a") && !subs.fits(1, in: "b") && subs.fits(2, in: nil) && !subs.fits(2, in: "c"))
        // Kitchen holds a folder, so it only fits right inside the shared folder; Garden fits in the others at the top.
        #expect(subs.targets(for: "a").isEmpty)
        #expect(subs.targets(for: "c").map(\.id) == ["a", "d"])
        #expect(subs.known("gone") == nil && subs.known(nil) == nil && subs.known("c") == "c")
    }

    @Test func aLoopEnds() {
        let loop = [SharedSubfolder(id: "a", title: "A", parentID: "b"), SharedSubfolder(id: "b", title: "B", parentID: "a")]
        #expect(loop.ancestors("a") == ["a", "b"])
        #expect(loop.inOrder().isEmpty)
    }

    @Test func theServersFolderAndListCarryThem() throws {
        let json = #"{"id":"f","revision":1,"title":"Home","subfolders":[{"id":"a","title":"Kitchen","parent_id":null,"icon":null,"color":null}]}"#
        let folder = try JSONDecoder().decode(SharedFolderRecord.self, from: Data(json.utf8))
        let store = try Store()
        try store.write { try folder.insert($0) }
        #expect(try store.fetch(SharedFolderRecord.self, id: "f")?.subfolders == [SharedSubfolder(id: "a", title: "Kitchen")])
        #expect(try store.sharedFolder(holding: "a")?.id == "f")
        // From a server that doesn't have them.
        let old = try JSONDecoder().decode(SharedFolderRecord.self, from: Data(#"{"id":"g","revision":1,"title":"Old"}"#.utf8))
        #expect(old.subfolders.isEmpty)
    }

    @Test func theSidebarNestsThemOrShowsTheListsFlat() throws {
        let store = try Store()
        try store.setMeta("user_id", "me")
        var folder = SharedFolderRecord(id: "f", revision: 1, title: "Home", createdByID: "me")
        folder.subfoldersValue = subs
        let mine = FolderMembershipRecord(id: "m", revision: 1, userID: "me", sharedFolderID: "f", role: "editor", canInvite: false, status: "accepted", invitedByID: nil, sidebarPosition: "a0")
        try store.write { [folder] db in
            try folder.insert(db)
            try mine.insert(db)
            for (id, sub) in [("top", nil), ("soups", "b"), ("stray", "gone")] as [(String, String?)] {
                var list = ListRecord(id: id, title: id, position: id, sharedFolderID: "f")
                list.subfolderID = sub
                try list.insert(db)
            }
        }
        func lists(_ nested: Bool) throws -> [String] {
            guard case .sharedFolder(_, _, let lists)? = try store.sidebar(nested: nested).first else { return [] }
            return lists.map(\.id)
        }
        #expect(try lists(true) == ["stray", "top"])
        #expect(try lists(false) == ["soups", "stray", "top"])
        #expect(try store.subfolder(of: try #require(try store.fetch(ListRecord.self, id: "soups")))?.title == "Recipes")
        #expect(try store.canFill(sharedFolder: "f"))
    }

    @Test func offlineTheyCantChange() async throws {
        let store = try Store()
        try store.setMeta("user_id", "me")
        let engine = try SyncEngine(store: store, transport: NoServer(), userID: "me")
        await engine.setOffline(true)
        await #expect(throws: SyncEngine.EngineError.self) { try await engine.createSubfolder(title: "Kitchen", inSharedFolder: "f") }
    }
}

@Suite(.enabled(if: serverURL != nil), .serialized)
struct SharedSubfoldersIntegrationTests {
    @Test func sharingTakesTheFoldersAlongAndBothSeeThem() async throws {
        let ann = try await Device.signIn("ann")
        let bob = try await Device.signIn("bob")
        try await bob.engine.sync()
        let home = try await ann.engine.createPrivateFolder(title: "Home")
        let kitchen = try await ann.engine.createPrivateFolder(title: "Kitchen", inside: home.id)
        let soups = try await ann.engine.createList(title: "Soups", inPrivateFolder: kitchen.id)

        // The question counts what was just made here.
        let change = try await ann.engine.shareChange(privateFolder: home.id)
        #expect(change.folders == ["Kitchen"] && change.lists == ["Soups"] && change.skipped.isEmpty)
        let (shared, _) = try await ann.engine.sharePrivateFolder(home.id)
        #expect(try ann.store.fetchAll(PrivateFolderRecord.self).isEmpty)
        #expect(shared.subfolders.map(\.id) == [kitchen.id])

        let invite = try #require(try await ann.engine.inviteToFolder(email: try bob.email(), folderID: shared.id).member)
        try await bob.engine.sync()
        try await bob.engine.acceptFolderInvite(membershipID: invite.id)
        for _ in 0..<2 { try await bob.engine.sync() }
        #expect(try bob.store.fetch(ListRecord.self, id: soups.id)?.subfolderID == kitchen.id)

        // Bob makes one, names it, puts a list in it and drags Soups there; Ann sees it all.
        let garden = try await bob.engine.createSubfolder(title: "Gardn", inSharedFolder: shared.id)
        try await bob.engine.renameSubfolder(garden, title: "Garden")
        try await bob.engine.setSubfolderLook(garden, icon: nil, color: "green")
        let seeds = try await bob.engine.createList(title: "Seeds", inSharedFolder: shared.id, inSubfolder: garden)
        try await bob.engine.dropList(soups.id, in: .sharedSubfolder(garden, in: shared.id), .after(seeds.id))
        try await bob.engine.sync()
        try await ann.engine.sync()
        #expect(try ann.store.fetch(SharedFolderRecord.self, id: shared.id)?.subfolders.map(\.title) == ["Kitchen", "Garden"])
        #expect(try [seeds.id, soups.id].map { try ann.store.fetch(ListRecord.self, id: $0)?.subfolderID } == [garden, garden])

        // Dropped somewhere in the shared folder (the Mac's flat list): it stays in its subfolder.
        try await ann.engine.dropList(soups.id, in: .sharedFolder(shared.id), .before(seeds.id))
        #expect(try ann.store.fetch(ListRecord.self, id: soups.id)?.subfolderID == garden)

        // A private folder of Ann's goes in; then deleting Garden keeps its lists.
        let trips = try await ann.engine.createPrivateFolder(title: "Trips")
        let rome = try await ann.engine.createList(title: "Rome", inPrivateFolder: trips.id)
        let into = try await ann.engine.shareChange(privateFolder: trips.id, into: shared.id)
        #expect(into.gains.map(\.id) == [bob.engine.userID])
        _ = try await ann.engine.sharePrivateFolder(trips.id, into: shared.id, inside: kitchen.id)
        try await ann.engine.moveSubfolder(trips.id, inside: garden)
        try await ann.engine.deleteSubfolder(garden)
        for _ in 0..<2 { try await ann.engine.sync(); try await bob.engine.sync() }
        let folder = try #require(try bob.store.fetch(SharedFolderRecord.self, id: shared.id))
        #expect(folder.subfolders.children(of: nil).map(\.title) == ["Kitchen", "Trips"])
        #expect(try bob.store.fetch(ListRecord.self, id: rome.id)?.subfolderID == trips.id)
        #expect(try bob.store.fetch(ListRecord.self, id: seeds.id)?.subfolderID == nil)
        #expect(try ann.store.snapshot()["shared_folder/\(shared.id)"] == bob.store.snapshot()["shared_folder/\(shared.id)"])
    }
}
