import Foundation
import Testing
@testable import WxCore

/// A server for to-dos and files in memory: creates are idempotent and answer with the row as it is
/// now, writes need the current revision, as the real one. It can lose an answer (after
/// doing the work), refuse, and hold a request until it's let go.
private actor SmallServer: ApiTransport {
    var rows: [String: [String: JSONValue]] = [:]
    var loseNext = false
    var refuseNext = false
    var holdNext = false
    var held: CheckedContinuation<Void, Never>?
    var requests: [String] = []

    func lose() { loseNext = true }
    func refuse() { refuseNext = true }
    func hold() { holdNext = true }
    func letGo() { held?.resume(); held = nil }
    func waitUntilHeld() async { while held == nil { await _Concurrency.Task.yield() } }
    /// Someone else's change.
    func change(_ id: String, _ key: String, _ value: JSONValue) {
        var row = rows[id]!
        row[key] = value
        row["revision"] = .number(Double((row["revision"]?.intValue ?? 0) + 1))
        rows[id] = row
    }
    func live(_ id: String) -> [String: JSONValue]? { rows[id].flatMap { $0["deleted_at"] == nil ? $0 : nil } }

    func request(_ method: String, _ path: String, _ params: JSONValue) async throws -> JSONValue {
        requests.append("\(method) \(path.split(separator: "/").first ?? "")")
        if holdNext { holdNext = false; await withCheckedContinuation { held = $0 } }
        if refuseNext { refuseNext = false; throw ApiError(status: 422, body: ["error": "invalid"]) }
        let lost = loseNext
        loseNext = false
        let reply = try answer(method, path, params)
        if lost { throw URLError(.networkConnectionLost) }
        return reply
    }

    private func answer(_ method: String, _ path: String, _ params: JSONValue) throws -> JSONValue {
        let parts = path.split(separator: "/").map(String.init)
        let type = parts[0] == "files" ? "file" : parts[0] == "lists" ? "list" : "task"
        func reply(_ id: String) -> JSONValue {
            var body: [String: JSONValue] = ["object": .object(rows[id]!), "changes": [.object(rows[id]!)]]
            // A file not ready yet: where to send its bytes.
            if type == "file", rows[id]!["state"] != "ready" { body["upload_url"] = .string("http://storage.invalid/\(id)") }
            return .object(body)
        }
        if method == "POST", parts.count == 1 {
            let id = params["id"]!.stringValue!
            if let row = rows[id] {
                if row["deleted_at"] != nil { throw ApiError(status: 404, body: ["error": "not_found"]) }
                return reply(id)
            }
            rows[id] = params.objectValue!.merging(["type": .string(type), "revision": 1]) { $1 }
            return reply(id)
        }
        let id = parts[1]
        if method == "POST", parts.last == "restore", rows[id] != nil {
            rows[id]!["deleted_at"] = nil
            return reply(id)
        }
        guard let row = live(id) else { throw ApiError(status: 404, body: ["error": "not_found"]) }
        guard params["revision"]?.intValue == row["revision"]?.intValue else { throw ApiError(status: 409, body: ["current": .object(row)]) }
        if method == "DELETE" { rows[id]!["deleted_at"] = "2026-12-13T00:00:00Z" } else {
            rows[id]!.merge(params.objectValue!) { $1 }
        }
        rows[id]!["revision"] = .number(Double((row["revision"]?.intValue ?? 0) + 1))
        return reply(id)
    }
}

/// Holds an upload until it's opened.
private actor Gate {
    var waiting: CheckedContinuation<Void, Never>?
    var isOpen = false
    func wait() async { if !isOpen { await withCheckedContinuation { waiting = $0 } } }
    func waitUntilWaiting() async { while waiting == nil { await _Concurrency.Task.yield() } }
    func open() { isOpen = true; waiting?.resume(); waiting = nil }
}

@Suite struct SentCreateTests {
    /// An engine with a list the server has.
    private func start() async throws -> (SyncEngine, SmallServer, ListRecord) {
        let server = SmallServer()
        let e = try SyncEngine(store: Store(), transport: server, userID: "me")
        let list = try await e.createList(title: "List")
        try await e.pushPending()
        return (e, server, list)
    }
    /// Sends everything; a lost answer is what a dropped connection looks like.
    private func pushLosingTheAnswer(_ e: SyncEngine, _ server: SmallServer) async throws {
        await server.lose()
        await #expect(throws: URLError.self) { try await e.pushPending() }
    }
    private func settled(_ e: SyncEngine) async throws {
        for _ in 0..<3 { try await e.pushPending() }
        #expect(try e.store.hasPending() == false)
        #expect(try e.store.read { db in try Int.fetchOne(db, sql: "SELECT (SELECT COUNT(*) FROM sent_creates) + (SELECT COUNT(*) FROM bases)") } == 0)
    }

    @Test("A file's bytes on their way hold up nothing else: a to-do made meanwhile reaches the server first")
    func aBigUploadHoldsNothingUp() async throws {
        let (e, server, list) = try await start()
        let t = try await e.createTask(listID: list.id, title: "Receipts")
        try await e.pushPending()
        let path = FileManager.default.temporaryDirectory.appendingPathComponent("big-\(UUIDv7.generate()).bin")
        try Data("pretend this is large".utf8).write(to: path)
        defer { try? FileManager.default.removeItem(at: path) }
        let file = try await e.attachFile(to: t.id, path: path.path, contentType: "application/octet-stream")

        let gate = Gate()
        await e.setUploader { _, _, _ in await gate.wait() }
        let first = _Concurrency.Task { try await e.pushPending() }
        await gate.waitUntilWaiting()
        // The bytes are on their way: another change goes out now, not after them.
        let meanwhile = try await e.createTask(listID: list.id, title: "Meanwhile")
        try await e.pushPending()
        #expect(await server.live(meanwhile.id)?["title"] == "Meanwhile")
        #expect(await server.live(file.id)?["state"] != "ready")
        #expect(try e.store.fetch(FileRecord.self, id: file.id)?.state == "pending")

        await gate.open()
        try await first.value
        #expect(await server.live(file.id)?["state"] == "ready")
        try await settled(e)
    }

    @Test("A file whose bytes couldn't be sent stays to be tried again; the rest goes on")
    func aFailedUploadIsTriedAgain() async throws {
        let (e, server, list) = try await start()
        let t = try await e.createTask(listID: list.id, title: "Receipts")
        let path = FileManager.default.temporaryDirectory.appendingPathComponent("r-\(UUIDv7.generate()).txt")
        try Data("milk".utf8).write(to: path)
        defer { try? FileManager.default.removeItem(at: path) }
        let file = try await e.attachFile(to: t.id, path: path.path, contentType: "text/plain")
        let after = try await e.createTask(listID: list.id, title: "After the file")
        await e.setUploader { _, _, _ in throw URLError(.timedOut) }
        try await e.pushPending()
        #expect(await server.live(after.id) != nil)
        #expect(try e.store.fetch(FileRecord.self, id: file.id)?.state == "pending")
        await e.setUploader { _, _, _ in }
        try await settled(e)
        #expect(await server.live(file.id)?["state"] == "ready")
    }

    @Test("An edit made after a create whose answer was lost reaches the server")
    func editedAfterALostAnswer() async throws {
        let (e, server, list) = try await start()
        let t = try await e.createTask(listID: list.id, title: "first")
        try await pushLosingTheAnswer(e, server)
        #expect(await server.live(t.id)?["title"] == "first")
        try await e.updateTask(t.id) { $0.title = "second" }
        try await settled(e)
        #expect(try await e.task(t.id).title == "second")
        #expect(await server.live(t.id)?["title"] == "second")
    }

    @Test("Someone else's change meanwhile is kept, whether or not I edited it too")
    func othersChangeMeanwhile() async throws {
        let (e, server, list) = try await start()
        let mine = try await e.createTask(listID: list.id, title: "a")
        try await pushLosingTheAnswer(e, server)
        let untouched = mine.id
        await server.change(untouched, "due_date", "2026-12-24")
        try await settled(e)
        #expect(try await e.task(untouched).dueDate == "2026-12-24")

        let both = try await e.createTask(listID: list.id, title: "b")
        try await pushLosingTheAnswer(e, server)
        await server.change(both.id, "due_date", "2026-12-24")
        try await e.updateTask(both.id) { $0.title = "b, edited" }
        try await settled(e)
        let here = try await e.task(both.id)
        #expect(here.title == "b, edited" && here.dueDate == "2026-12-24")
        let there = await server.live(both.id)
        #expect(there?["title"] == "b, edited" && there?["due_date"] == "2026-12-24")
    }

    @Test("Deleting something whose create's answer was lost deletes it on the server")
    func deletedAfterALostAnswer() async throws {
        let (e, server, list) = try await start()
        let t = try await e.createTask(listID: list.id, title: "first")
        try await pushLosingTheAnswer(e, server)
        try await e.deleteTask(t.id)
        try await settled(e)
        #expect(await server.live(t.id) == nil)

        // Undo: the server has it, so the server brings it back.
        #expect(try await e.undoDelete()?.title == "first")
        #expect(await server.live(t.id)?["title"] == "first")
        #expect(try await e.task(t.id).title == "first")
        try await settled(e)
    }

    @Test("Deleted and brought back before anything got through: it's made once, as it was")
    func deletedAndUndoneBeforeSending() async throws {
        let (e, server, list) = try await start()
        let t = try await e.createTask(listID: list.id, title: "first")
        try await pushLosingTheAnswer(e, server)
        try await e.updateTask(t.id) { $0.title = "second" }
        try await e.deleteTask(t.id)
        _ = try await e.undoDelete()
        try await settled(e)
        #expect(await server.live(t.id)?["title"] == "second")
    }

    @Test("A create that never left is simply forgotten when it's deleted")
    func deletedBeforeSending() async throws {
        let (e, server, list) = try await start()
        let t = try await e.createTask(listID: list.id, title: "first")
        try await e.deleteTask(t.id)
        #expect(try e.store.pending(.task, t.id) == nil)
        #expect(await server.rows[t.id] == nil)
        _ = try await e.undoDelete()
        try await settled(e)
        #expect(await server.live(t.id)?["title"] == "first")
    }

    @Test("Deleted while its create is on the way: deleted there too")
    func deletedWhileSending() async throws {
        let (e, server, list) = try await start()
        let t = try await e.createTask(listID: list.id, title: "first")
        await server.hold()
        async let push: Void = e.pushPending()
        await server.waitUntilHeld()
        try await e.deleteTask(t.id)
        await server.letGo()
        try await push
        try await settled(e)
        #expect(await server.live(t.id) == nil)
    }

    @Test("Undoing a delete while it's being sent brings it back for good")
    func undoneWhileDeleting() async throws {
        let (e, server, list) = try await start()
        let t = try await e.createTask(listID: list.id, title: "first")
        try await e.pushPending()
        try await e.deleteTask(t.id)
        await server.hold()
        async let push: Void = e.pushPending()
        await server.waitUntilHeld()
        async let undone = e.undoDelete()
        for _ in 0..<50 { await _Concurrency.Task.yield() }
        await server.letGo()
        try await push
        #expect(try await undone?.title == "first")
        try await settled(e)
        #expect(await server.live(t.id) != nil)
        #expect(try await e.task(t.id).title == "first")
    }

    @Test("A refused edit doesn't take the correction made meanwhile with it")
    func correctedWhileBeingRefused() async throws {
        let (e, server, list) = try await start()
        let t = try await e.createTask(listID: list.id, title: "first")
        try await e.pushPending()
        try await e.updateTask(t.id) { $0.title = "refused" }
        await server.hold()
        await server.refuse()
        async let push: Void = e.pushPending()
        await server.waitUntilHeld()
        try await e.updateTask(t.id) { $0.title = "corrected" }
        await server.letGo()
        try await push
        try await settled(e)
        #expect(try await e.task(t.id).title == "corrected")
        #expect(await server.live(t.id)?["title"] == "corrected")

        // Nothing newer: the refused edit is undone, as before.
        try await e.updateTask(t.id) { $0.title = "refused" }
        await server.refuse()
        try await e.pushPending()
        #expect(try await e.task(t.id).title == "corrected")
        #expect(try e.store.hasPending() == false)
    }

    @Test("A refused create doesn't take the correction with it, and alone it's undone")
    func createCorrectedWhileBeingRefused() async throws {
        let (e, server, list) = try await start()
        let t = try await e.createTask(listID: list.id, title: "refused")
        await server.hold()
        await server.refuse()
        async let push: Void = e.pushPending()
        await server.waitUntilHeld()
        try await e.updateTask(t.id) { $0.title = "corrected" }
        await server.letGo()
        try await push
        try await settled(e)
        #expect(await server.live(t.id)?["title"] == "corrected")

        let other = try await e.createTask(listID: list.id, title: "refused")
        await server.refuse()
        try await e.pushPending()
        #expect(try e.store.fetch(TaskRecord.self, id: other.id) == nil)
        #expect(try e.store.hasPending() == false)
    }

    @Test("A file whose last answer was lost is done at the next try, not pending forever")
    func fileReadyAlready() async throws {
        let (e, server, list) = try await start()
        let t = try await e.createTask(listID: list.id, title: "Trip")
        try await e.pushPending()
        let path = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try Data("abc".utf8).write(to: path)
        defer { try? FileManager.default.removeItem(at: path) }
        let f = try await e.attachFile(to: t.id, path: path.path, contentType: "text/plain")
        try await pushLosingTheAnswer(e, server)
        await server.change(f.id, "state", "ready")
        try await settled(e)
        #expect(try e.store.fetch(FileRecord.self, id: f.id)?.state == "ready")
        #expect(try e.store.read { db in try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM file_uploads") } == 0)
    }

    @Test("A list made twice (its answer was lost) is walked, not trusted: others may have added to it")
    func listSentAgainIsWalked() async throws {
        let (e, server, _) = try await start()
        let list = try await e.createList(title: "Trip")
        try await pushLosingTheAnswer(e, server)
        try await settled(e)
        #expect(try e.store.revision(of: .list, id: list.id) == -1)
    }
}
