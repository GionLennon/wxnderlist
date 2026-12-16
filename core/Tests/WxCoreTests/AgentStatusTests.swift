import Foundation
import Testing
@testable import WxCore

/// A to-do assigned to an agent shows queued until the agent does something
/// on it after it was assigned, then working; it's part of the row's value.
struct AgentStatusTests {
    let assigned = Date(timeIntervalSince1970: 1_800_000_000)

    func store(assignee: String? = "claude", assignedAt: Date? = nil) throws -> Store {
        let store = try Store(path: nil)
        try store.write { db in
            try ListRecord(id: "l1", revision: 1, title: "House", position: "a0").insert(db)
            try UserRecord(id: "claude", revision: 1, rootID: nil, name: "Claude (Ann)", email: "a@agents", avatarKey: nil, kind: "agent", ownerID: "ann").insert(db)
            try UserRecord(id: "ann", revision: 1, rootID: nil, name: "Ann", email: "ann@x", avatarKey: nil, kind: "person", ownerID: nil).insert(db)
            var task = TaskRecord(id: "t1", revision: 1, listID: "l1", title: "Plan the garden", position: "a0", assigneeID: assignee, assignedByID: "ann")
            task.assignedAt = ISO8601DateFormatter().string(from: assignedAt ?? assigned)
            try task.insert(db)
        }
        return store
    }

    func status(_ store: Store) throws -> AgentWorkStatus? {
        try store.agentStatus(for: try #require(try store.fetch(TaskRecord.self, id: "t1")))
    }

    func comment(_ store: Store, by: String, at: Date) throws {
        try store.write { db in
            try CommentRecord(id: UUIDv7.generate(now: at), revision: 1, taskID: "t1", listID: "l1", authorID: by, text: "hi", editedAt: nil).insert(db)
        }
    }

    @Test func queuedUntilTheAgentActsThenWorking() throws {
        let store = try store()
        #expect(try status(store) == .queued)
        try comment(store, by: "ann", at: assigned.addingTimeInterval(5))
        #expect(try status(store) == .queued)
        try comment(store, by: "claude", at: assigned.addingTimeInterval(10))
        #expect(try status(store) == .working)
    }

    @Test func aSessionLinkFromTheAgentMeansWorking() throws {
        let store = try store()
        try store.write { db in
            try LinkRecord(id: UUIDv7.generate(now: assigned.addingTimeInterval(2)), revision: 1, taskID: "t1", listID: "l1",
                           url: "https://claude.ai/code/session_1", title: "Claude session", position: "a0", createdByID: "claude").insert(db)
        }
        #expect(try status(store) == .working)
    }

    @Test func workFromBeforeItWasAssignedAgainDoesNotCount() throws {
        let store = try store(assignedAt: assigned.addingTimeInterval(60))
        try comment(store, by: "claude", at: assigned)
        #expect(try status(store) == .queued)
    }

    @Test func peopleAndDoneToDosHaveNoStatus() throws {
        #expect(try status(try store(assignee: "ann")) == nil)
        #expect(try status(try store(assignee: nil)) == nil)
        let store = try store()
        try store.write { db in try db.execute(sql: "UPDATE tasks SET completed = 1 WHERE id = 't1'") }
        #expect(try status(store) == nil)
    }

    @Test func theStatusIsPartOfTheRow() throws {
        let store = try store()
        let task = try #require(try store.fetch(TaskRecord.self, id: "t1"))
        #expect(TaskRowContent.make(task, store: store, pending: PendingCompletions(), showList: false).agentStatus == .queued)
    }
}
