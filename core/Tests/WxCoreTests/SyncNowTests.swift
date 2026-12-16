import Foundation
import Testing
@testable import WxCore

/// A server whose first request waits until it's let go; every request then
/// fails (one per sync, so the count is the number of syncs).
actor GatedServer: ApiTransport {
    var requests = 0
    var gate: CheckedContinuation<Void, Never>?
    var open = false

    func request(_ method: String, _ path: String, _ params: JSONValue) async throws -> JSONValue {
        requests += 1
        if !open { await withCheckedContinuation { gate = $0 } }
        throw ApiError(status: 503, body: "offline")
    }

    func letGo() {
        open = true
        gate?.resume()
        gate = nil
    }
}

/// `syncNow` waits for a sync already under way and then runs its own: a fresh
/// install's launch sync was under way when the first look at the store came,
/// and `syncNow` returned at once with nothing there yet.
struct SyncNowTests {
    func until(_ condition: () async -> Bool) async throws {
        for _ in 0..<500 {
            if await condition() { return }
            try await _Concurrency.Task.sleep(for: .milliseconds(10))
        }
        Issue.record("waited 5 seconds")
    }

    @Test func syncNowWaitsForTheSyncUnderWayThenSyncsAgain() async throws {
        let server = GatedServer()
        let engine = try SyncEngine(store: try Store(), transport: server, userID: "me")
        let transport = SocketTransport(baseURL: URL(string: "http://localhost:1")!, token: "t", userID: "me")
        let coordinator = SyncCoordinator(engine: engine, transport: transport, interval: .seconds(3600), debounce: .milliseconds(1), watchNetwork: false)

        // The launch sync, held at its first request.
        let launch = _Concurrency.Task { await coordinator.syncOnce() }
        try await until { await server.requests == 1 }

        // A caller asks to sync now: it waits, and nothing more is sent yet.
        let asked = _Concurrency.Task { await coordinator.syncNow() }
        try await until { await coordinator.idleWaiters.count == 1 }
        #expect(await server.requests == 1)

        // The launch sync ends; the caller's own sync runs before it returns.
        await server.letGo()
        await launch.value
        await asked.value
        #expect(await server.requests == 2)
        #expect(await coordinator.syncing == false)
    }

    @Test func syncNowWithNothingUnderWaySyncsOnce() async throws {
        let server = GatedServer()
        await server.letGo()
        let engine = try SyncEngine(store: try Store(), transport: server, userID: "me")
        let transport = SocketTransport(baseURL: URL(string: "http://localhost:1")!, token: "t", userID: "me")
        let coordinator = SyncCoordinator(engine: engine, transport: transport, interval: .seconds(3600), debounce: .milliseconds(1), watchNetwork: false)
        await coordinator.syncNow()
        #expect(await server.requests == 1)
    }
}
