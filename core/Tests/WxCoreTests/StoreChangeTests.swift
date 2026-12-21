import Foundation
import Synchronization
import Testing
@testable import WxCore

/// What each commit can show (`StoreChange`): saving a page must not make the lists draw again.
@Suite struct StoreChangeTests {
    final class Changes: Sendable {
        let seen = Mutex<[StoreChange]>([])
        /// The changes since the last time this was asked.
        func take() -> [StoreChange] { seen.withLock { let all = $0; $0 = []; return all } }
    }

    /// A list with a to-do and a page item, both with a page the server has (revision 1).
    func setUp() async throws -> (SyncEngine, Changes, StoreObserver, todo: String, note: String) {
        let store = try Store()
        try store.setMeta("user_id", "me")
        let engine = try SyncEngine(store: store, transport: NoServer(), userID: "me")
        let list = try await engine.createList(title: "Trip")
        let todo = try await engine.createTask(listID: list.id, title: "Pack")
        let note = try await engine.createTask(listID: list.id, title: "Ideas")
        try await store.db.write { db in
            var item = note
            item.kind = .page
            try item.update(db)
        }
        for id in [todo.id, note.id] { try await engine.editPage(taskID: id, [.append([.text("Socks", id: "b-" + id)])]) }
        try await store.db.write { db in
            try db.execute(sql: "DELETE FROM pending; DELETE FROM bases; UPDATE pages SET revision = 1")
        }
        let changes = Changes()
        let observer = store.observeChanges { change in changes.seen.withLock { $0.append(change) } }
        return (engine, changes, observer, todo.id, note.id)
    }

    @Test func typingOnAToDosPageChangesOnlyPages() async throws {
        let (engine, changes, observer, todo, _) = try await setUp()
        defer { observer.cancel() }
        try await engine.editPage(taskID: todo, [.setText(block: "b-" + todo, text: "Socks and shoes")])
        #expect(changes.take() == [.pages])
        #expect(try engine.store.search("shoes").count == 1)
    }

    @Test func aPageItemsRowShowsItsText() async throws {
        let (engine, changes, observer, _, note) = try await setUp()
        defer { observer.cancel() }
        try await engine.editPage(taskID: note, [.setText(block: "b-" + note, text: "Socks and shoes")])
        #expect(changes.take() == [.everything])
    }

    /// The server's answer to a page's save, and the revisions its live update moves.
    @Test func theAnswerToASaveIsBookkeeping() async throws {
        let (engine, changes, observer, todo, _) = try await setUp()
        defer { observer.cancel() }
        try await engine.editPage(taskID: todo, [.setText(block: "b-" + todo, text: "Shoes")])
        _ = changes.take()
        let page = try #require(try engine.store.page(forTask: todo))
        var answer = try page.json()
        answer["type"] = "page"
        answer["revision"] = 2
        answer["updated_at"] = "2026-12-21T10:00:00Z"
        try await engine.applyWriteReply(["object": .object(answer)], for: try #require(try engine.store.pending(.page, page.id)))
        #expect(changes.take() == [.bookkeeping])
        #expect(try engine.store.page(forTask: todo)?.revision == 2)
        #expect(try engine.store.page(forTask: todo)?.updatedAt == "2026-12-21T10:00:00Z")
        #expect(try engine.store.pending(.page, page.id) == nil)

        try await engine.store.db.write { db in
            for table in ["tasks", "lists", "list_memberships", "roots"] { try db.execute(sql: "UPDATE \(table) SET revision = revision + 1") }
        }
        #expect(changes.take() == [.bookkeeping])

        // Someone else's writing in the answer is drawn.
        let doc = try PageDocument(bytes: page.body)
        try doc.apply([.setText(block: "b-" + todo, text: "Boots")])
        answer["body"] = .string(doc.save().base64EncodedString())
        answer["plain_text"] = "Boots"
        answer["revision"] = 3
        let object = JSONValue.object(answer)
        try await engine.store.db.write { db in try SyncEngine.storeServerObject(db, object, keepRevision: false) }
        #expect(changes.take() == [.pages])
        #expect(try engine.store.page(forTask: todo)?.plainText == "Boots")
    }

    @Test func anythingElseIsEverything() async throws {
        let (engine, changes, observer, todo, _) = try await setUp()
        defer { observer.cancel() }
        try await engine.updateTask(todo) { $0.title = "Pack the bag" }
        #expect(changes.take() == [.everything])
        try await engine.addSubtask(to: todo, title: "Charger")
        #expect(changes.take().allSatisfy { $0 == .everything })
        // A page and a to-do in one commit; a page that goes.
        try await engine.store.db.write { db in try db.execute(sql: "UPDATE pages SET plain_text = 'x'; UPDATE tasks SET starred = 1, revision = 9") }
        #expect(changes.take() == [.everything])
        try await engine.store.db.write { db in try db.execute(sql: "DELETE FROM pages") }
        #expect(changes.take() == [.everything])
        // Both kinds of update of one table in one commit, whichever comes last.
        try await engine.store.db.write { db in try db.execute(sql: "UPDATE tasks SET starred = 0; UPDATE tasks SET revision = 10") }
        #expect(changes.take() == [.everything])
    }

    @Test func nothingWrittenOrTakenBackSaysNothing() async throws {
        let (engine, changes, observer, todo, _) = try await setUp()
        struct Stop: Error {}
        try? await engine.store.db.write { db in
            try db.execute(sql: "UPDATE tasks SET title = 'x'")
            throw Stop()
        }
        _ = try await engine.store.db.read { db in try TaskRecord.fetchOne(db, key: todo) }
        #expect(changes.take().isEmpty)
        try await engine.editPage(taskID: todo, [.setText(block: "b-" + todo, text: "Hat")])
        #expect(changes.take() == [.pages])
        observer.cancel()
        try await engine.editPage(taskID: todo, [.setText(block: "b-" + todo, text: "Scarf")])
        #expect(changes.take().isEmpty)
    }
}
