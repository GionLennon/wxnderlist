import Foundation
import Testing
@testable import WxCore

/// Someone's own server that was put back from a backup (RestoredServer): an app asks before it
/// sends or fetches anything.
struct RestoredServerTests {
    /// A server that was restored (or not), and what it was asked after the join.
    final class Server: WebSocketConnector, @unchecked Sendable {
        let lock = NSLock()
        private var _restored: String?
        private var _requests: [String] = []
        var restored: String? {
            get { lock.withLock { _restored } }
            set { lock.withLock { _restored = newValue } }
        }
        var requests: [String] { lock.withLock { _requests } }

        func connect(to url: URL) async throws -> WebSocketConnection {
            FakeSocket { [weak self] frame, socket in
                guard let self, let parts = frame.arrayValue, let event = parts[3].stringValue else { return }
                if event == "phx_join" {
                    var reply: [String: JSONValue] = ["push": false]
                    if let restored = self.restored { reply["restored"] = .string(restored) }
                    return socket.reply(to: frame, status: "ok", response: .object(reply))
                }
                if event == "request" {
                    self.lock.withLock { self._requests.append("\(parts[4]["method"]?.stringValue ?? "") \(parts[4]["path"]?.stringValue ?? "")") }
                }
                socket.reply(to: frame, status: "ok", response: ["object": ["id": "root", "revision": 1]])
            }
        }
    }

    final class Asked: @unchecked Sendable {
        let lock = NSLock()
        private var _all: [String] = []
        var all: [String] { lock.withLock { _all } }
        func add(_ restored: String) { lock.withLock { _all.append(restored) } }
    }

    func make(synced: Bool = true) async throws -> (SyncCoordinator, Server, Asked) {
        let server = Server(), asked = Asked(), store = try Store()
        if synced { try store.write { db in try RootRecord(id: "root", revision: 1).insert(db) } }
        let transport = SocketTransport(baseURL: URL(string: "http://test")!, token: "t", userID: "me", connector: server)
        let coordinator = SyncCoordinator(engine: try SyncEngine(store: store, transport: transport, userID: "me"), transport: transport, watchNetwork: false)
        await coordinator.onRestoredServer { asked.add($0) }
        return (coordinator, server, asked)
    }

    @Test func nothingIsSentOrFetchedUntilThePersonChooses() async throws {
        let (coordinator, server, asked) = try await make()
        try await coordinator.syncAndWait()
        #expect(asked.all.isEmpty)
        #expect(server.requests == ["GET /root"])

        await coordinator.transport.disconnect()
        server.restored = "a1"
        for _ in 0..<2 { await #expect(throws: RestoredServer.Waiting.self) { try await coordinator.syncAndWait() } }
        #expect(asked.all == ["a1", "a1"])
        #expect(server.requests == ["GET /root"])
        #expect(UserFacingError.syncStatus(for: RestoredServer.Waiting()) == .failed(RestoredServer.title))

        // Keep Going: it syncs, and this restore isn't asked about again.
        try await coordinator.keepGoing(afterRestore: "a1")
        try await coordinator.syncAndWait()
        await coordinator.transport.disconnect()
        try await coordinator.syncAndWait()
        #expect(asked.all == ["a1", "a1"])
        #expect(server.requests.count == 3)

        // The next restore is.
        await coordinator.transport.disconnect()
        server.restored = "b2"
        await #expect(throws: RestoredServer.Waiting.self) { try await coordinator.syncAndWait() }
        #expect(asked.all.last == "b2")
    }

    @Test func aNewSignInHasNothingToLoseAndIsNeverAsked() async throws {
        let (coordinator, server, asked) = try await make(synced: false)
        server.restored = "a1"
        #expect(try await coordinator.transport.ensureConnected())
        // It has synced since: still the same restore.
        try coordinator.engine.store.write { db in try RootRecord(id: "root", revision: 1).insert(db) }
        await coordinator.transport.disconnect()
        #expect(try await coordinator.transport.ensureConnected())
        #expect(asked.all.isEmpty)
    }

    @Test func everythingOnThisDeviceIsInTheExport() throws {
        let store = try Store()
        try store.setMeta("user_id", "ann")
        try store.write { db in try ListRecord(id: "trip", revision: 1, title: "Trip", position: "a0").insert(db) }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).sqlite")
        defer { try? FileManager.default.removeItem(at: url) }
        // Twice: the save panel may have picked a file that's there.
        for _ in 0..<2 { try store.export(to: url) }
        #expect(try Store(path: url.path).snapshot() == store.snapshot())
    }
}
