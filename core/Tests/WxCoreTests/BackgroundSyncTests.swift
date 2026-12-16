import Foundation
import Testing
@testable import WxCore

/// What happened, in order, from any task.
actor Events {
    var all: [String] = []
    func add(_ event: String) { all.append(event) }
}

/// A door the work waits at until it's opened (or the run is stopped).
actor Door {
    var open = false
    var waiting: [CheckedContinuation<Void, Never>] = []
    func wait() async {
        if open { return }
        await withCheckedContinuation { waiting.append($0) }
    }
    func openUp() {
        open = true
        let w = waiting
        waiting = []
        for c in w { c.resume() }
    }
}

struct Stopped: Error {}

/// One background sync on iOS's clock: done, failed, or out of time, each reported once.
struct BackgroundSyncRunTests {
    @Test func aFinishedSyncIsASuccess() async {
        let events = Events()
        let run = BackgroundSyncRun(work: { await events.add("work") }, stop: { await events.add("stop") })
        let outcome = await run.run()
        #expect(outcome == .synced)
        #expect(BackgroundRefresh.succeeded(outcome))
        #expect(await events.all == ["work"])
    }

    @Test func aFailedSyncIsNotASuccess() async {
        let run = BackgroundSyncRun(work: { throw ApiError(status: 503, body: "down") }, stop: {})
        let outcome = await run.run()
        guard case .failed(let why) = outcome else { Issue.record("not failed: \(outcome)"); return }
        #expect(why.contains("503"))
        #expect(!BackgroundRefresh.succeeded(outcome))
    }

    @Test func iOSEndingTheTimeStopsTheSyncAndReportsOnceItHasStopped() async {
        // The work waits on the "socket" until stop closes it, like a request in flight.
        let events = Events()
        let socket = Door()
        let run = BackgroundSyncRun(
            deadline: .seconds(60),
            work: {
                await events.add("work started")
                await socket.wait()
                await events.add("work ended")
                throw Stopped()
            },
            stop: {
                await events.add("stop")
                await socket.openUp()
            })
        let outcome = Task { await run.run() }
        while await events.all.isEmpty { try? await Task.sleep(for: .milliseconds(5)) }
        // The expirationHandler.
        await run.expire()
        #expect(await outcome.value == .expired)
        #expect(!BackgroundRefresh.succeeded(.expired))
        // Reported after the work stopped: nothing is written after the task completes.
        #expect(await events.all == ["work started", "stop", "work ended"])
    }

    @Test func theDeadlineEndsARunIOSForgotAbout() async {
        let events = Events()
        let socket = Door()
        let run = BackgroundSyncRun(
            deadline: .milliseconds(50),
            work: { await socket.wait(); throw Stopped() },
            stop: { await events.add("stop"); await socket.openUp() })
        let started = ContinuousClock.now
        #expect(await run.run() == .expired)
        #expect(ContinuousClock.now - started < .seconds(5))
        #expect(await events.all == ["stop"])
    }

    @Test func workThatWontStopStillReportsAfterTheGrace() async {
        // Something that ignores both the closed socket and cancellation: the task still completes in time.
        let run = BackgroundSyncRun(
            deadline: .milliseconds(30), grace: .milliseconds(50),
            work: { await Door().wait() },
            stop: {})
        let started = ContinuousClock.now
        #expect(await run.run() == .expired)
        #expect(ContinuousClock.now - started < .seconds(5))
    }

    @Test func timeUpBeforeItBeganMeansItNeverStarts() async {
        let events = Events()
        let run = BackgroundSyncRun(work: { await events.add("work") }, stop: { await events.add("stop") })
        await run.expire()
        #expect(await run.run() == .expired)
        #expect(await events.all == [])
    }

    @Test func theOutcomeIsReportedOnce() async {
        let events = Events()
        let run = BackgroundSyncRun(work: { await events.add("work") }, stop: { await events.add("stop") })
        #expect(await run.run() == .synced)
        // A late expirationHandler changes nothing, and running again doesn't sync again.
        await run.expire()
        #expect(await run.run() == .synced)
        #expect(await events.all == ["work"])
    }

    @Test func theIdentifierAndTheNextTime() {
        // Info.plist's BGTaskSchedulerPermittedIdentifiers is "$(PRODUCT_BUNDLE_IDENTIFIER).refresh".
        #expect(BackgroundRefresh.identifier(bundleID: "app.example.lists") == "app.example.lists.refresh")
        let now = Date(timeIntervalSince1970: 1_000_000)
        #expect(BackgroundRefresh.earliestBegin(after: now) == now.addingTimeInterval(15 * 60))
        // Well inside iOS's ~30 seconds.
        #expect(BackgroundRefresh.deadline < .seconds(30))
    }
}

// MARK: - The coordinator in the background, against a fake server

/// A fake server on a fake socket: joins succeed, `GET /root` answers an
/// unchanged root (so a sync is one request), and every connection is new.
final class SocketServer: WebSocketConnector, @unchecked Sendable {
    let lock = NSLock()
    private var _connections = 0
    private var _roots = 0
    private var _joins: [String] = []
    private var _sockets: [FakeSocket] = []
    /// While set, `GET /root` waits for it.
    nonisolated(unsafe) var gate: Door?
    nonisolated(unsafe) var failRoot = false

    var connections: Int { lock.withLock { _connections } }
    var roots: Int { lock.withLock { _roots } }
    var joins: [String] { lock.withLock { _joins } }

    /// The server closes every open socket (a deploy, a dead proxy).
    func dropAll() { for socket in lock.withLock({ _sockets }) { socket.close() } }

    func connect(to url: URL) async throws -> WebSocketConnection {
        let socket = FakeSocket { [weak self] frame, socket in
            guard let self, let parts = frame.arrayValue else { return }
            switch parts[3].stringValue {
            case "phx_join":
                self.lock.withLock { self._joins.append(parts[2].stringValue ?? "") }
                socket.reply(to: frame, status: "ok", response: [:])
            case "request" where parts[4]["path"]?.stringValue == "/root":
                self.lock.withLock { self._roots += 1 }
                let gate = self.gate, fail = self.failRoot
                Task {
                    await gate?.wait()
                    if fail {
                        socket.reply(to: frame, status: "error", response: ["status": 503, "body": ["error": "down"]])
                    } else {
                        socket.reply(to: frame, status: "ok", response: ["object": ["id": "root", "revision": 1]])
                    }
                }
            default:
                socket.reply(to: frame, status: "ok", response: [:])
            }
        }
        lock.withLock {
            _connections += 1
            _sockets.append(socket)
        }
        return socket
    }
}

struct BackgroundCoordinatorTests {
    func make(interval: Duration = .seconds(3600)) throws -> (SyncCoordinator, SocketServer) {
        let server = SocketServer()
        let transport = SocketTransport(baseURL: URL(string: "http://test")!, token: "t", userID: "me", connector: server)
        let store = try Store()
        try store.write { db in try RootRecord(id: "root", revision: 1).insert(db) }
        let engine = try SyncEngine(store: store, transport: transport, userID: "me")
        return (SyncCoordinator(engine: engine, transport: transport, interval: interval, debounce: .milliseconds(1), watchNetwork: false), server)
    }

    func eventually(_ condition: @Sendable () async -> Bool) async -> Bool {
        for _ in 0..<300 {
            if await condition() { return true }
            try? await Task.sleep(for: .milliseconds(10))
        }
        return false
    }

    @Test func syncAndWaitWaitsForASyncUnderWayThenSyncsAgain() async throws {
        // A background refresh while the launch sync is still going: it must not
        // return at once (as syncNow does), or the task completes before anything came in.
        let (coordinator, server) = try make()
        let gate = Door()
        server.gate = gate
        let first = Task { await coordinator.syncNow() }
        #expect(await eventually { server.roots == 1 })
        let done = Events()
        let second = Task {
            try await coordinator.syncAndWait()
            await done.add("done")
        }
        try await Task.sleep(for: .milliseconds(100))
        #expect(await done.all.isEmpty)
        await gate.openUp()
        await first.value
        try await second.value
        #expect(server.roots == 2)
    }

    @Test func aFailedSyncThrows() async throws {
        let (coordinator, server) = try make()
        server.failRoot = true
        await #expect(throws: ApiError.self) { try await coordinator.syncAndWait() }
    }

    @Test func aBackgroundSyncClosesTheSocketAndFrontOpensAFreshOne() async throws {
        let (coordinator, server) = try make()
        try await coordinator.syncInBackground()
        #expect(server.roots == 1)
        #expect(await coordinator.transport.client.isConnected == false)
        #expect(await coordinator.inBackground)
        // Back in front: a sync at once (the loop's nudge) on a new connection.
        await coordinator.start()
        #expect(await eventually { server.roots >= 2 })
        // That sync has ended (the server saw its request before it answered): one still under
        // way keeps its socket and the nudge syncs again on it, with no new connection to count.
        #expect(await eventually { await !coordinator.syncing })
        let before = server.connections
        await coordinator.enterForeground()
        #expect(await eventually { server.roots >= 3 })
        #expect(server.connections == before + 1)
        #expect(await coordinator.inBackground == false)
        #expect(await coordinator.transport.client.isConnected)
        await coordinator.stop()
    }

    @Test func inTheBackgroundTheIntervalDoesNotSync() async throws {
        let (coordinator, server) = try make(interval: .milliseconds(50))
        await coordinator.start()
        #expect(await eventually { server.roots >= 2 })  // the first sync, then the interval's
        await coordinator.enterBackground()
        // Ten intervals: at most the one sync already past its wait (it was in front then).
        let before = server.roots
        try await Task.sleep(for: .milliseconds(500))
        let roots = server.roots
        #expect(roots <= before + 1)
        // An asked-for sync still runs (a widget's tick, say).
        await coordinator.nudge()
        #expect(await eventually { server.roots == roots + 1 })
        await coordinator.stop()
    }

    @Test func enterForegroundWithoutBackgroundDoesNothing() async throws {
        let (coordinator, server) = try make()
        try await coordinator.syncAndWait()
        await coordinator.enterForeground()
        try await Task.sleep(for: .milliseconds(50))
        #expect(server.connections == 1)
        #expect(await coordinator.transport.client.isConnected)
    }
}

/// A fresh socket joins again what was open on the old one: a page, a list's presence.
struct TopicRejoinTests {
    @Test func aFreshSocketJoinsOpenTopicsAgainButNotLeftOnes() async throws {
        let server = SocketServer()
        let transport = SocketTransport(baseURL: URL(string: "http://test")!, token: "t", userID: "me", connector: server)
        try await transport.join("page:1")
        try await transport.join("list:2")
        try await transport.leave("list:2")
        #expect(server.joins == ["user:me", "page:1", "list:2"])

        await transport.disconnect()
        try await transport.ensureConnected()
        #expect(server.joins == ["user:me", "page:1", "list:2", "user:me", "page:1"])

        // Joining what the fresh socket just joined again doesn't join twice.
        await transport.disconnect()
        try await transport.join("page:1")
        #expect(server.joins.suffix(2) == ["user:me", "page:1"])
    }

    @Test func aTopicJoinedTwiceIsLeftWhenBothLeave() async throws {
        let server = SocketServer()
        let transport = SocketTransport(baseURL: URL(string: "http://test")!, token: "t", userID: "me", connector: server)
        try await transport.join("page:1")
        try await transport.join("page:1")  // a second window on the same page
        try await transport.leave("page:1")
        await transport.disconnect()
        try await transport.ensureConnected()
        #expect(server.joins.last == "page:1")
        try await transport.leave("page:1")
        await transport.disconnect()
        try await transport.ensureConnected()
        #expect(server.joins.last == "user:me")
    }
}
