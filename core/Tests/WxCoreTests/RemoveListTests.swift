import Foundation
import GRDB
import Testing
@testable import WxCore

/// A list that goes (deleted, or you lost access) leaves nothing of it on the device:
/// no row in any table that has a list_id, whatever kind of row it is.
struct RemoveListTests {
    @Test func nothingOfARemovedListStays() async throws {
        let store = try Store()
        try store.setMeta("user_id", "me")
        let engine = try SyncEngine(store: store, transport: NoServer(), userID: "me")
        let list = try await engine.createList(title: "Trip")
        let task = try await engine.createTask(listID: list.id, title: "Pack")
        _ = try await engine.addSubtask(to: task.id, title: "Socks")
        _ = try await engine.addLink(to: task.id, url: "https://example.com/tents")
        _ = try await engine.addComment(to: task.id, text: "Bring a hat")
        _ = try await engine.editPage(taskID: task.id, [.append([.text("Tents and hats")])])
        _ = try await engine.addItem("https://example.com/map", toList: list.id)

        try store.write { try SyncEngine.removeListLocally($0, list.id) }

        let left = try store.read { db in
            let tables = try String.fetchAll(db, sql: "SELECT name FROM sqlite_master WHERE type = 'table'")
            return try tables.filter { try db.columns(in: $0).contains { $0.name == "list_id" } }
                .filter { try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM \($0) WHERE list_id = ?", arguments: [list.id])! > 0 }
        }
        #expect(left.isEmpty, "rows of the removed list stay in \(left)")
    }
}
