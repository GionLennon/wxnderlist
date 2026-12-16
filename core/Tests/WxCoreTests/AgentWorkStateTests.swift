import Foundation
import Testing
@testable import WxCore

/// Waiting or working, and until when the agent is at work now (its eyes move):
/// fixtures/agent-work.json, which the server's Wx.AgentWork.state/7 passes too.
struct AgentWorkStateTests {
    struct Fixture: Decodable {
        let window_seconds: Double
        let cases: [Case]
    }
    struct Case: Decodable {
        let name: String
        let assignee: String
        let assigned_at: String?
        let due_date: String?
        let today: String?
        let now: String?
        let claimed: Bool
        let acts: [Act]
        let status: String
        let live_until: String?
        let live_at: [LiveAt]
    }
    struct Act: Decodable { let by: String; let id: String }
    struct LiveAt: Decodable { let now: String; let live: Bool }

    func date(_ s: String) throws -> Date { try #require(Store.parseServerTime(s), "\(s)") }

    @Test func theFixture() throws {
        let f = try Fixtures.load("agent-work.json", as: Fixture.self)
        #expect(AgentWorkState.window == f.window_seconds)
        for c in f.cases {
            let state = AgentWorkState.of(assignee: c.assignee, assignedAt: try c.assigned_at.map(date), claimed: c.claimed,
                                          acts: c.acts.map { ($0.by, $0.id) }, due: c.due_date, today: c.today ?? "2026-12-13",
                                          now: try date(c.now ?? "2026-12-13T10:00:00.000Z"))
            #expect(state.status.rawValue == c.status, "\(c.name)")
            #expect(state.liveUntil == (try c.live_until.map(date)), "\(c.name): \(String(describing: state.liveUntil))")
            for l in c.live_at { #expect(state.isLive(at: try date(l.now)) == l.live, "\(c.name) at \(l.now)") }
        }
    }

    /// The store reads the acts from synced rows: a comment, a link and a subtask by the agent.
    @Test func fromTheStore() throws {
        let assigned = Date(timeIntervalSince1970: 1_800_000_000)
        let store = try Store(path: nil)
        try store.write { db in
            try ListRecord(id: "l1", revision: 1, title: "House", position: "a0").insert(db)
            try UserRecord(id: "claude", revision: 1, rootID: nil, name: "Claude", email: "a@agents", avatarKey: nil, kind: "agent", ownerID: "ann").insert(db)
            var task = TaskRecord(id: "t1", revision: 1, listID: "l1", title: "Plan the garden", position: "a0", assigneeID: "claude", assignedByID: "ann")
            task.assignedAt = ISO8601DateFormatter().string(from: assigned)
            try task.insert(db)
        }
        func state() throws -> AgentWorkState? { try store.agentWorkState(for: try #require(try store.fetch(TaskRecord.self, id: "t1"))) }
        #expect(try state() == AgentWorkState(status: .queued, liveUntil: nil))
        let at = assigned.addingTimeInterval(30)
        try store.write { db in
            try CommentRecord(id: UUIDv7.generate(now: at), revision: 1, taskID: "t1", listID: "l1", authorID: "claude", text: "On it", editedAt: nil).insert(db)
        }
        let s = try #require(try state())
        #expect(s.status == .working)
        let until = try #require(s.liveUntil)
        #expect(abs(until.timeIntervalSince(at) - AgentWorkState.window) < 0.002)
        #expect(s.isLive(at: at.addingTimeInterval(599)))
        #expect(!s.isLive(at: at.addingTimeInterval(601)))
        // The row's face carries it, so the drawers stop the eyes then.
        let row = TaskRowContent.make(try #require(try store.fetch(TaskRecord.self, id: "t1")), store: store, pending: PendingCompletions(), showList: false)
        #expect(row.agent?.liveUntil == until)
    }
}
