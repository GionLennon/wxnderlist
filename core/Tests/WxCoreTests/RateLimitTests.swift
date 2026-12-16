import Foundation
import Testing
@testable import WxCore

/// A server whose rate limits are full (429) until `open` is set; then it takes
/// every write. Its root never changes, so walks stop right away.
final class LimitedServer: ApiTransport, @unchecked Sendable {
    var open = false
    var writes: [String] = []

    func request(_ method: String, _ path: String, _ params: JSONValue) async throws -> JSONValue {
        if method == "GET", path == "/root" { return ["object": ["id": "root", "revision": 1]] }
        guard open else {
            throw ApiError(status: 429, body: [
                "error": "rate_limited", "message": "Too many new to-dos at once. Try again in 5 minutes.", "retry_after": 300,
            ])
        }
        writes.append("\(method) \(path)")
        var object = params.objectValue ?? [:]
        object["revision"] = .number(Double((params["revision"]?.intValue ?? 0) + 1))
        object["type"] = .string(path.split(separator: "/").first == "tasks" ? "task" : "comment")
        if object["id"] == nil, let id = path.split(separator: "/").last { object["id"] = .string(String(id)) }
        return ["object": .object(object), "changes": [.object(object)]]
    }
}

struct RateLimitTests {
    @Test func tooManyAtOnceKeepsWhatYouTypedAndSendsItLater() async throws {
        let server = LimitedServer()
        let store = try Store()
        try store.write { db in
            try RootRecord(id: "root", revision: 1).insert(db)
            try ListRecord(id: "l1", revision: 1, title: "Trip").insert(db)
            try TaskRecord(id: "t1", revision: 2, listID: "l1", title: "Pack", position: "a0").insert(db)
        }
        let engine = try SyncEngine(store: store, transport: server, userID: "me")

        let task = try await engine.createTask(listID: "l1", title: "Socks")
        let comment = try await engine.addComment(to: task.id, text: "Wool ones")
        try await engine.updateTask("t1") { $0.title = "Pack bags" }

        // The server says too many: sync throws its plain message, and nothing is undone.
        let error = await #expect(throws: ApiError.self) { try await engine.sync() }
        #expect(error?.isRateLimited == true)
        #expect(error?.isRefusal == false)
        #expect(error?.message == "Too many new to-dos at once. Try again in 5 minutes.")
        #expect(error?.retryAfter == 300)
        #expect(try store.fetch(TaskRecord.self, id: task.id)?.title == "Socks")
        #expect(try store.pending(.task, task.id)?.kind == .create)
        #expect(try store.fetch(CommentRecord.self, id: comment.id)?.text == "Wool ones")
        #expect(try store.pending(.comment, comment.id)?.kind == .create)
        #expect(try store.fetch(TaskRecord.self, id: "t1")?.title == "Pack bags")
        #expect(try store.pending(.task, "t1")?.kind == .update)

        // Later the server takes more: everything goes, in order.
        server.open = true
        try await engine.sync()
        #expect(try store.pending(.task, task.id) == nil)
        #expect(try store.pending(.comment, comment.id) == nil)
        #expect(try store.pending(.task, "t1") == nil)
        #expect(server.writes.first == "POST /tasks")
        #expect(server.writes.contains("POST /comments"))
        #expect(try store.fetch(TaskRecord.self, id: "t1")?.title == "Pack bags")
    }

    @Test func otherFourHundredsAreStillRefusals() {
        #expect(ApiError(status: 422, body: [:]).isRefusal)
        #expect(ApiError(status: 404, body: [:]).isRefusal)
        #expect(!ApiError(status: 429, body: [:]).isRefusal)
        #expect(!ApiError(status: 503, body: [:]).isRefusal)
    }
}
