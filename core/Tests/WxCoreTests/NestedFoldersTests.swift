import Foundation
import Testing
@testable import WxCore

/// Private folders inside private folders: the server's rules (`folders_test.exs`) on the phone.
struct NestedFoldersTests {
    func setup() async throws -> (SyncEngine, Store) {
        let store = try Store()
        try store.setMeta("user_id", "me")
        return (try SyncEngine(store: store, transport: NoServer(), userID: "me"), store)
    }

    @Test func aFolderGoesInsideAnotherAndShowsUnderIt() async throws {
        let (engine, store) = try await setup()
        let work = try await engine.createPrivateFolder(title: "Work")
        let clients = try await engine.createPrivateFolder(title: "Clients", inside: work.id)
        #expect(try store.fetch(PrivateFolderRecord.self, id: clients.id)?.parentID == work.id)
        // The tree: the sidebar without the nested folder, and the folder's own folders.
        let ids = { (nested: Bool) in try store.sidebar(nested: nested).map(\.id) }
        #expect(try ids(false).sorted() == ["folder:\(work.id)", "folder:\(clients.id)"].sorted())
        #expect(try ids(true) == ["folder:\(work.id)"])
        #expect(try store.subfolders(of: work.id).map(\.folder.id) == [clients.id])
        #expect(try store.folderPath(clients.id) == "Work › Clients")
        #expect(try store.folderDepth(clients.id) == 2)
    }

    @Test func foldersGoThreeLevelsDeepAtMost() async throws {
        let (engine, store) = try await setup()
        let a = try await engine.createPrivateFolder(title: "A")
        let b = try await engine.createPrivateFolder(title: "B", inside: a.id)
        let c = try await engine.createPrivateFolder(title: "C", inside: b.id)
        await #expect(throws: SyncEngine.EngineError.self) { _ = try await engine.createPrivateFolder(title: "D", inside: c.id) }
        // A new folder may go in A or B, not in C.
        #expect(Set(try store.folderParents(for: nil).map(\.id)) == [a.id, b.id])
        // Moving A (3 levels with its folders) into anything is too deep, to the top is fine.
        let other = try await engine.createPrivateFolder(title: "Other")
        await #expect(throws: SyncEngine.EngineError.self) { try await engine.moveFolder(a.id, inside: other.id) }
        // B (2 levels with C) can go into Other: Other, B, C is 3.
        try await engine.moveFolder(b.id, inside: other.id)
        #expect(try store.fetch(PrivateFolderRecord.self, id: b.id)?.parentID == other.id)
        #expect(try store.folderDepth(c.id) == 3)
    }

    @Test func aFolderNeverGoesInsideItselfOrAFolderInsideIt() async throws {
        let (engine, store) = try await setup()
        let a = try await engine.createPrivateFolder(title: "A")
        let b = try await engine.createPrivateFolder(title: "B", inside: a.id)
        await #expect(throws: SyncEngine.EngineError.self) { try await engine.moveFolder(a.id, inside: a.id) }
        await #expect(throws: SyncEngine.EngineError.self) { try await engine.moveFolder(a.id, inside: b.id) }
        #expect(try store.folderParents(for: a.id).isEmpty)
        try await engine.moveFolder(b.id, inside: nil)
        #expect(try store.fetch(PrivateFolderRecord.self, id: b.id)?.parentID == nil)
    }

    @Test func deletingAFolderMovesItsFoldersUpOneLevel() async throws {
        let (engine, store) = try await setup()
        let a = try await engine.createPrivateFolder(title: "A")
        let b = try await engine.createPrivateFolder(title: "B", inside: a.id)
        let c = try await engine.createPrivateFolder(title: "C", inside: b.id)
        try await engine.deletePrivateFolder(b.id)
        #expect(try store.fetch(PrivateFolderRecord.self, id: c.id)?.parentID == a.id)
        try await engine.deletePrivateFolder(a.id)
        #expect(try store.fetch(PrivateFolderRecord.self, id: c.id)?.parentID == nil)
        #expect(try store.sidebar(nested: true).map(\.id) == ["folder:\(c.id)"])
    }

    @Test func theServersFolderCarriesItsParent() throws {
        let json = #"{"id":"f","revision":1,"user_id":"me","title":"Clients","sidebar_position":"a0","parent_id":"p"}"#
        let folder = try JSONDecoder().decode(PrivateFolderRecord.self, from: Data(json.utf8))
        #expect(folder.parentID == "p")
        #expect(try folder.json()["parent_id"] == .string("p"))
        let old = try JSONDecoder().decode(PrivateFolderRecord.self, from: Data(#"{"id":"f","revision":1,"user_id":"me","title":"x","sidebar_position":"a0"}"#.utf8))
        #expect(old.parentID == nil)
    }
}
