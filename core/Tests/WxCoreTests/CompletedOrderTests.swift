import Foundation
import Testing
@testable import WxCore

/// Completed to-dos are newest first. One ticked off just now goes straight to
/// the top and stays there when the server's time arrives: it never shows
/// last first (a missing time sorting as the oldest) and then jumps.
struct CompletedOrderTests {
    func task(_ id: String, at: String?) -> TaskRecord {
        var t = TaskRecord(id: id, revision: 1, listID: "l", title: id, position: "a0")
        t.completed = true
        t.completedAt = at
        return t
    }

    @Test func newestFirstWithNoTimeYetOnTop() {
        let tasks = [task("old", at: "2026-12-01T10:00:00.000000Z"), task("just-now", at: nil), task("new", at: "2026-12-05T10:00:00.000000Z")]
        #expect(Store.newestCompletedFirst(tasks).map(\.id) == ["just-now", "new", "old"])
    }

    @Test func tickingOffOfflineGoesToTheTopAndStaysWhenTheServerAnswers() async throws {
        let store = try Store()
        try store.setMeta("user_id", "me")
        let engine = try SyncEngine(store: store, transport: NoServer(), userID: "me")
        let list = try await engine.createList(title: "Errands")
        let earlier = try await engine.createTask(listID: list.id, title: "Earlier")
        let now = try await engine.createTask(listID: list.id, title: "Now")
        try await engine.completeTask(earlier.id)
        // Earlier was completed yesterday, by the server's clock.
        try store.write { db in
            var t = try TaskRecord.fetchOne(db, key: earlier.id)!
            t.completedAt = "2026-12-05T09:00:00.000000Z"
            try t.update(db)
        }
        try await engine.completeTask(now.id)
        let ticked = try #require(try store.fetch(TaskRecord.self, id: now.id))
        #expect(ticked.completedAt != nil)
        let done = { Store.newestCompletedFirst(try store.sortedTasks(inList: list.id).filter(\.completed)).map(\.title) }
        #expect(try done() == ["Now", "Earlier"])
        // The server's time for it, a little later than ours: still first.
        try store.write { db in
            var t = try TaskRecord.fetchOne(db, key: now.id)!
            t.completedAt = SyncEngine.completedTime(Date().addingTimeInterval(1))
            try t.update(db)
        }
        #expect(try done() == ["Now", "Earlier"])
        // Unticked: no time.
        try await engine.completeTask(now.id, false)
        #expect(try store.fetch(TaskRecord.self, id: now.id)?.completedAt == nil)
    }
}
