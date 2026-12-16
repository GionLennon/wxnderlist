import Testing
@testable import WxCore

/// Starring moves a to-do to the top in a list I've sorted by hand, too (not only in the shared order).
struct StarInPrivateOrderTests {
    @Test func starringAndUnstarringInMyOwnOrder() async throws {
        let engine = try SyncEngine(store: try Store(), transport: NoServer(), userID: "me")
        let list = try await engine.createList(title: "Groceries")
        let a = try await engine.createTask(listID: list.id, title: "a")
        let b = try await engine.createTask(listID: list.id, title: "b")
        let c = try await engine.createTask(listID: list.id, title: "c")
        try await engine.setSort(listID: list.id, "manual")
        try await engine.reorderTaskPrivately(a.id, .top)
        try await engine.reorderTaskPrivately(c.id, .bottom)
        #expect(try engine.store.sortedTasks(inList: list.id).map(\.title) == ["a", "b", "c"])

        try await engine.updateTask(c.id) { $0.starred = true }
        #expect(try engine.store.sortedTasks(inList: list.id).map(\.title) == ["c", "a", "b"])
        try await engine.updateTask(b.id) { $0.starred = true }
        #expect(try engine.store.sortedTasks(inList: list.id).map(\.title) == ["b", "c", "a"])

        // Unstarring puts it right after the starred ones.
        try await engine.updateTask(b.id) { $0.starred = false }
        #expect(try engine.store.sortedTasks(inList: list.id).map(\.title) == ["c", "b", "a"])

        // A starred one further down (not in the starred group at the top) stays where it is.
        try await engine.reorderTaskPrivately(c.id, .bottom)
        #expect(try engine.store.sortedTasks(inList: list.id).map(\.title) == ["b", "a", "c"])
        try await engine.updateTask(c.id) { $0.starred = false }
        #expect(try engine.store.sortedTasks(inList: list.id).map(\.title) == ["b", "a", "c"])
    }
}
