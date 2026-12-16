import Foundation
import Testing
@testable import WxCore

/// A server that answers GET tasks with a revision, refuses the first PUT
/// with a 409 (someone else changed it), then accepts.
final class FakeServer: ApiTransport, @unchecked Sendable {
    var calls: [String] = []
    var revision = 3
    var conflictOnce = true

    func request(_ method: String, _ path: String, _ params: JSONValue) async throws -> JSONValue {
        calls.append("\(method) \(path)")
        switch method {
        case "GET":
            return ["objects": [["id": "t1", "revision": .number(Double(revision)), "completed": false]]]
        default:
            if conflictOnce {
                conflictOnce = false
                revision = 4
                throw ApiError(status: 409, body: "conflict")
            }
            #expect(params["revision"]?.intValue == 4)
            #expect(params["completed"]?.boolValue == true)
            return ["object": ["id": "t1"]]
        }
    }
}

struct WidgetActionsTests {
    @Test func completingFromAWidgetQueuesUpdatesTheSnapshotAndRetriesConflicts() async throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("widget-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: base) }
        WidgetSnapshot(date: "2026-11-27", items: [
            .init(id: "t1", title: "Call mom", list: "Inbox", overdue: false, starred: false),
            .init(id: "t2", title: "Pay rent", list: "Home", overdue: true, starred: true),
        ], count: 2).save(base: base)

        let server = FakeServer()
        #expect(await WidgetActions.complete("t1", base: base, transport: server))
        #expect(server.calls == ["GET /tasks", "PUT /tasks/t1", "GET /tasks", "PUT /tasks/t1"])
        #expect(WidgetSnapshot.load(base: base)?.items.map(\.id) == ["t2"])
        #expect(WidgetSnapshot.load(base: base)?.count == 1)
        #expect(WidgetActions.queued(base: base) == ["t1"])

        // The app applies the queue to its store (and empties it).
        let engine = try SyncEngine(store: try Store(), transport: NoServer(), userID: "me")
        let list = try await engine.createList(title: "Inbox")
        let task = try await engine.createTask(listID: list.id, title: "Call mom", id: "t1")
        #expect(try await engine.applyWidgetActions(base: base) == 1)
        #expect(try engine.store.fetch(TaskRecord.self, id: task.id)?.completed == true)
        #expect(WidgetActions.queued(base: base).isEmpty)
    }

    /// The List widget: each list's open to-dos (not pages, not done) in the list's order, Inbox
    /// first; the one picked, or the Inbox when none is (or it's gone); ticking one drops it.
    @Test func listSnapshotsShowAListsOpenToDos() async throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("widget-lists-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: base) }
        let engine = try SyncEngine(store: try Store(), transport: NoServer(), userID: "me")
        let chores = try await engine.createList(title: "🧹 Chores")
        var inbox = try await engine.createList(title: "Inbox")
        inbox.isInbox = true
        let stored = inbox
        try await engine.store.write { db in try stored.update(db) }
        let dishes = try await engine.createTask(listID: chores.id, title: "Dishes")
        let laundry = try await engine.createTask(listID: chores.id, title: "Laundry")
        let done = try await engine.createTask(listID: chores.id, title: "Trash")
        try await engine.updateTask(done.id) { $0.completed = true }
        _ = try await engine.createTask(listID: inbox.id, title: "Call mom")

        let snapshot = try WidgetSnapshot.make(engine.store)
        #expect(snapshot.lists?.map(\.title) == ["Inbox", "Chores"])
        let shown = snapshot.list(chores.id)
        #expect(shown?.emoji == "🧹")
        // The list's order (a new to-do goes at the top).
        #expect(shown?.items.map(\.title) == ["Laundry", "Dishes"])
        #expect(shown?.count == 2)
        #expect(snapshot.list(nil)?.title == "Inbox")
        #expect(snapshot.list("gone")?.title == "Inbox")

        snapshot.save(base: base)
        _ = await WidgetActions.complete(dishes.id, base: base, transport: NoServer())
        let after = WidgetSnapshot.load(base: base)?.list(chores.id)
        #expect(after?.items.map(\.id) == [laundry.id])
        #expect(after?.count == 1)
    }

    /// The share sheet takes the page's title once it's read, unless a title was typed.
    @Test func shareTitleIsThePagesUnlessOneWasTyped() {
        let captured = "www.instagram.com/p/DggC3HBJ4eG"
        #expect(SharedInbox.titleAfterPreview(captured, captured: captured, previewTitle: " A photo by Ann ") == "A photo by Ann")
        #expect(SharedInbox.titleAfterPreview("Mine", captured: captured, previewTitle: "A photo by Ann") == "Mine")
        #expect(SharedInbox.titleAfterPreview(captured, captured: captured, previewTitle: nil) == captured)
        #expect(SharedInbox.titleAfterPreview(captured, captured: captured, previewTitle: "  ") == captured)
    }

    /// The add field previews what adding would make a link of.
    @Test func theAddFieldPreviewsALinkBeingTyped() {
        #expect(MixedAdd.previewAddress("https://example.com/a") == "https://example.com/a")
        #expect(MixedAdd.previewAddress("Read this https://example.com/a") == "https://example.com/a")
        #expect(MixedAdd.previewAddress("https://example.com/a for later") == "https://example.com/a")
        #expect(MixedAdd.previewAddress("call mom") == nil)
        #expect(MixedAdd.previewAddress("https://") == nil)
        #expect(MixedAdd.previewAddress("see https://example.com/a and more") == nil)
    }

    @Test func authRoundTripsAndSigningOutRemovesIt() {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("widget-auth-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: base) }
        WidgetActions.saveAuth(.init(server: "http://localhost:4000", token: "abc"), base: base)
        #expect(WidgetActions.loadAuth(base: base)?.token == "abc")
        WidgetActions.saveAuth(nil, base: base)
        #expect(WidgetActions.loadAuth(base: base) == nil)
    }
}
