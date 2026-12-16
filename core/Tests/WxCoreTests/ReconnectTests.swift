import Foundation
import Testing
@testable import WxCore

/// Nothing polls: a dropped socket connects again by itself, a failed sync
/// retries with backoff, and the heartbeat (the ping-pong) finds a dead socket.
struct ReconnectTests {
    func eventually(_ condition: @Sendable () async -> Bool) async -> Bool {
        for _ in 0..<300 {
            if await condition() { return true }
            try? await Task.sleep(for: .milliseconds(10))
        }
        return false
    }

    actor LostReply: ApiTransport {
        var ids: [String] = []
        func request(_ method: String, _ path: String, _ params: JSONValue) async throws -> JSONValue {
            var object = try #require(params.objectValue)
            ids.append(try #require(object["id"]?.stringValue))
            if ids.count == 1 { throw PhoenixClient.ClientError.timeout }
            object["revision"] = 1
            object["type"] = "comment"
            return ["object": .object(object)]
        }
    }

    @Test func aTimedOutCommentKeepsItsIDUntilAcknowledged() async throws {
        let server = LostReply()
        let store = try Store()
        try store.write { db in
            try ListRecord(id: "l", revision: 1, title: "Work", position: "a0").insert(db)
            try TaskRecord(id: "t", revision: 1, listID: "l", title: "Plan", position: "a0").insert(db)
        }
        let engine = try SyncEngine(store: store, transport: server, userID: "me")
        let comment = try await engine.addComment(to: "t", text: "On it")
        await #expect(throws: PhoenixClient.ClientError.self) { try await engine.pushPending() }
        #expect(try store.pending(.comment, comment.id) != nil)
        let next = try SyncEngine(store: store, transport: server, userID: "me")
        try await next.pushPending()
        try await next.pushPending()
        #expect(await server.ids == [comment.id, comment.id])
        #expect(try store.pending(.comment, comment.id) == nil)
        #expect(try store.fetchAll(CommentRecord.self).count == 1)
    }

    func make(server: SocketServer) throws -> SyncCoordinator {
        let transport = SocketTransport(baseURL: URL(string: "http://test")!, token: "t", userID: "me", connector: server)
        let store = try Store()
        try store.write { db in try RootRecord(id: "root", revision: 1).insert(db) }
        let engine = try SyncEngine(store: store, transport: transport, userID: "me")
        // An hour's interval: anything that happens here isn't the safety net.
        return SyncCoordinator(engine: engine, transport: transport, interval: .seconds(3600), debounce: .milliseconds(1),
                               watchNetwork: false, reconnectJitter: .zero, retry: .milliseconds(20))
    }

    @Test func aDroppedSocketConnectsAgainAndSyncsAtOnce() async throws {
        let server = SocketServer()
        let coordinator = try make(server: server)
        await coordinator.start()
        #expect(await eventually { server.roots == 1 && server.connections == 1 })
        server.dropAll()
        #expect(await eventually { server.connections == 2 && server.roots == 2 })
        await coordinator.stop()
    }

    // Each GET /root on the fake server is a walk.

    @Test func aNudgeAfterLocalEditsPushesWithoutWalking() async throws {
        let server = SocketServer()
        let coordinator = try make(server: server)
        await coordinator.start()
        #expect(await eventually { server.roots == 1 })
        await coordinator.nudge()
        #expect(await eventually { await coordinator.engine.syncs == 2 })
        #expect(server.roots == 1)  // the change comes back over the socket with its revisions
        await coordinator.stop()
    }

    @Test func aWetPathWalksEvenAfterLocalEdits() async throws {
        let server = SocketServer()
        let coordinator = try make(server: server)
        await coordinator.start()
        #expect(await eventually { server.roots == 1 })
        // A refused write (or a command's reply) marks the path wet: the root at -1.
        try coordinator.engine.store.write { db in try db.execute(sql: "UPDATE roots SET revision = -1") }
        await coordinator.nudge()
        #expect(await eventually { server.roots == 2 })
        await coordinator.stop()
    }

    @Test func aLiveUpdateThatCantBeAppliedOnItsOwnWalks() async throws {
        let server = SocketServer()
        let coordinator = try make(server: server)
        await coordinator.start()
        #expect(await eventually { server.roots == 1 })
        // The server counts the request before returning its reply. Wait for the walk
        // to release the network lock or applyLive correctly buffers the update.
        #expect(await eventually { await !coordinator.engine.networkBusy })
        // No revisions (an older server): wet paint, and the walk is owed.
        let walk = try await coordinator.engine.applyLive([["type": "task", "id": "t1", "list_id": "l1", "title": "x", "revision": 2]])
        #expect(walk)
        await coordinator.nudge()
        #expect(await eventually { server.roots == 2 })
        await coordinator.stop()
    }

    @Test func noReconnectInTheBackground() async throws {
        let server = SocketServer()
        let coordinator = try make(server: server)
        await coordinator.start()
        #expect(await eventually { server.roots == 1 })
        await coordinator.enterBackground()
        server.dropAll()
        try await Task.sleep(for: .milliseconds(200))
        #expect(server.connections == 1)
        await coordinator.stop()
    }

    @Test func aFailedSyncRetriesWithBackoffUntilItWorks() async throws {
        let server = SocketServer()
        server.failRoot = true
        let coordinator = try make(server: server)
        await coordinator.start()
        #expect(await eventually { server.roots >= 3 })
        server.failRoot = false
        let tried = server.roots
        #expect(await eventually { server.roots > tried })
        // Working again: back to waiting (an hour here), no more tries.
        try await Task.sleep(for: .milliseconds(300))
        let settled = server.roots
        try await Task.sleep(for: .milliseconds(300))
        #expect(server.roots == settled)
        await coordinator.stop()
    }

    @Test func backoffDoublesUpToAMinute() {
        #expect(SyncCoordinator.backoff(.seconds(1), failures: 1) == .seconds(1))
        #expect(SyncCoordinator.backoff(.seconds(1), failures: 2) == .seconds(2))
        #expect(SyncCoordinator.backoff(.seconds(1), failures: 4) == .seconds(8))
        #expect(SyncCoordinator.backoff(.seconds(1), failures: 7) == .seconds(60))
        #expect(SyncCoordinator.backoff(.seconds(1), failures: 500) == .seconds(60))
    }

    @Test func anUnansweredHeartbeatClosesTheSocketAndSaysSo() async throws {
        // Answers joins, never heartbeats: alive as TCP, dead as a channel.
        let socket = FakeSocket { frame, socket in
            if frame.arrayValue![3] == "phx_join" { socket.reply(to: frame, status: "ok", response: [:]) }
        }
        let client = PhoenixClient(url: URL(string: "ws://test")!, connector: FakeConnector(socket: socket),
                                   heartbeatInterval: .milliseconds(20), timeout: .milliseconds(50))
        let drops = Events()
        await client.onDrop { Task { await drops.add("drop") } }
        try await client.connect()
        try await client.join("user:1")
        #expect(await eventually { await client.isConnected == false })
        #expect(await eventually { await drops.all == ["drop"] })
    }

    @Test func answeredHeartbeatsKeepItOpen() async throws {
        let socket = FakeSocket { frame, socket in socket.reply(to: frame, status: "ok", response: [:]) }
        let client = PhoenixClient(url: URL(string: "ws://test")!, connector: FakeConnector(socket: socket),
                                   heartbeatInterval: .milliseconds(20), timeout: .milliseconds(50))
        try await client.connect()
        // Three heartbeats, each answered (waited for, not counted at a set moment: slower machines, Linux).
        let beats: @Sendable () -> Int = { socket.lock.withLock { socket.sent.filter { $0.arrayValue?[3] == "heartbeat" }.count } }
        #expect(await eventually { beats() >= 3 })
        #expect(await client.isConnected)
        await client.disconnect()
    }

    @Test func disconnectingOnPurposeIsNotADrop() async throws {
        let socket = FakeSocket { frame, socket in socket.reply(to: frame, status: "ok", response: [:]) }
        let client = PhoenixClient(url: URL(string: "ws://test")!, connector: FakeConnector(socket: socket))
        let drops = Events()
        await client.onDrop { Task { await drops.add("drop") } }
        try await client.connect()
        await client.disconnect()
        try await Task.sleep(for: .milliseconds(100))
        #expect(await drops.all.isEmpty)
    }
}
