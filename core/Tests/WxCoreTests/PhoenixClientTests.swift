import Foundation
import Testing
@testable import WxCore

/// A fake socket whose "server" answers each frame with a closure.
final class FakeSocket: WebSocketConnection, @unchecked Sendable {
    let lock = NSLock()
    var sent: [JSONValue] = []
    let incoming: AsyncStream<String>
    let continuation: AsyncStream<String>.Continuation
    let respond: @Sendable (JSONValue, FakeSocket) -> Void

    init(respond: @escaping @Sendable (JSONValue, FakeSocket) -> Void) {
        var c: AsyncStream<String>.Continuation!
        incoming = AsyncStream { c = $0 }
        continuation = c
        self.respond = respond
    }

    func send(_ text: String) async throws {
        let frame = try JSONDecoder().decode(JSONValue.self, from: Data(text.utf8))
        lock.withLock { sent.append(frame) }
        respond(frame, self)
    }

    func deliver(_ frame: JSONValue) { continuation.yield(frame.description) }

    func receive() async throws -> String {
        var iterator = incoming.makeAsyncIterator()
        guard let next = await iterator.next() else { throw PhoenixClient.ClientError.closed }
        return next
    }

    func close() { continuation.finish() }

    /// Replies to a frame: `[join_ref, ref, topic, "phx_reply", {status, response}]`.
    func reply(to frame: JSONValue, status: String, response: JSONValue) {
        let parts = frame.arrayValue!
        deliver([parts[0], parts[1], parts[2], "phx_reply", ["status": .string(status), "response": response]])
    }
}

struct FakeConnector: WebSocketConnector {
    let socket: FakeSocket
    func connect(to url: URL) async throws -> WebSocketConnection { socket }
}

struct PhoenixClientTests {
    /// A connector, or a socket, that fails the way the system does: with the address in the error.
    struct FailingConnector: WebSocketConnector {
        let connects: Bool
        struct Socket: WebSocketConnection {
            let error: Error
            func send(_ text: String) async throws { throw error }
            func receive() async throws -> String { try await Task.sleep(for: .seconds(60)); return "" }
            func close() {}
        }
        func connect(to url: URL) async throws -> WebSocketConnection {
            let error = NSError(domain: NSURLErrorDomain, code: NSURLErrorCannotConnectToHost, userInfo: [
                NSLocalizedDescriptionKey: "Could not connect to the server.", NSURLErrorFailingURLErrorKey: url,
                NSURLErrorFailingURLStringErrorKey: url.absoluteString,
            ])
            if !connects { throw error }
            return Socket(error: error)
        }
    }

    @Test(arguments: [false, true]) func aFailedConnectionNeverNamesTheToken(connects: Bool) async throws {
        let transport = SocketTransport(baseURL: URL(string: "http://lists.example:4000")!, token: "SECRET-TOKEN", userID: "u",
                                        connector: FailingConnector(connects: connects))
        let error = try #require(await #expect(throws: URLError.self) { _ = try await transport.request("GET", "/root", [:]) })
        #expect(error.code == .cannotConnectToHost, "still the same kind of error")
        #expect(error.localizedDescription == "Could not connect to the server.")
        for text in ["\(error)", String(reflecting: error), "\((error as NSError).userInfo)", DiagnosticLog.describe(error)] {
            #expect(!text.contains("SECRET") && !text.contains("token="), "\(text)")
        }
    }

    /// The real thing: a port nobody listens on.
    @Test func aRealRefusedConnectionNeverNamesTheToken() async throws {
        let transport = SocketTransport(baseURL: URL(string: "http://127.0.0.1:1")!, token: "SECRET-TOKEN", userID: "u")
        let error = try #require(await #expect(throws: (any Error).self) { _ = try await transport.request("GET", "/root", [:]) })
        let text = "\(error) \(String(reflecting: error)) \((error as NSError).userInfo) \(error.localizedDescription)"
        #expect(!text.contains("SECRET") && !text.contains("token="), "\(text)")
    }

    @Test func repliesAreMatchedToTheirPushesInAnyOrder() async throws {
        // Replies to requests are delayed in reverse order of arrival.
        let socket = FakeSocket { frame, socket in
            let parts = frame.arrayValue!
            if parts[3] == "phx_join" {
                socket.reply(to: frame, status: "ok", response: [:])
                return
            }
            let n = parts[4]["n"]?.intValue ?? 0
            Task {
                try? await Task.sleep(for: .milliseconds(50 - n))
                socket.reply(to: frame, status: "ok", response: ["n": .number(Double(n))])
            }
        }
        let client = PhoenixClient(url: URL(string: "ws://test")!, connector: FakeConnector(socket: socket))
        try await client.connect()
        try await client.join("user:1")

        let results = try await withThrowingTaskGroup(of: (Int, Int).self) { group in
            for n in 0..<40 {
                group.addTask {
                    let reply = try await client.push("user:1", event: "request", payload: ["n": .number(Double(n))])
                    return (n, reply.response["n"]?.intValue ?? -1)
                }
            }
            var all: [(Int, Int)] = []
            for try await r in group { all.append(r) }
            return all
        }

        #expect(results.count == 40)
        #expect(results.allSatisfy { $0.0 == $0.1 })
    }

    @Test func errorRepliesAndJoinFailures() async throws {
        let socket = FakeSocket { frame, socket in
            let topic = frame.arrayValue![2].stringValue!
            if topic == "user:other" {
                socket.reply(to: frame, status: "error", response: ["reason": "unauthorized"])
            } else {
                socket.reply(to: frame, status: frame.arrayValue![3] == "phx_join" ? "ok" : "error", response: ["status": 409])
            }
        }
        let client = PhoenixClient(url: URL(string: "ws://test")!, connector: FakeConnector(socket: socket))
        try await client.connect()

        await #expect(throws: PhoenixClient.ClientError.self) { try await client.join("user:other") }

        try await client.join("user:1")
        let reply = try await client.push("user:1", event: "request", payload: [:])
        #expect(reply.status == "error")
        #expect(reply.response["status"] == 409)
    }

    @Test func serverPushesArriveAsMessages() async throws {
        let socket = FakeSocket { frame, socket in socket.reply(to: frame, status: "ok", response: [:]) }
        let client = PhoenixClient(url: URL(string: "ws://test")!, connector: FakeConnector(socket: socket))
        try await client.connect()
        try await client.join("user:1")

        socket.deliver([nil, nil, "user:1", "change", ["objects": [["type": "task", "id": "t1"]]]])

        var iterator = client.messages.makeAsyncIterator()
        let message = await iterator.next()
        #expect(message?.event == "change")
        #expect(message?.payload["objects"]?.arrayValue?.count == 1)
    }

    @Test func aClosedConnectionFailsInFlightPushes() async throws {
        let socket = FakeSocket { frame, socket in
            if frame.arrayValue![3] == "phx_join" { socket.reply(to: frame, status: "ok", response: [:]) }
            else { socket.close() }
        }
        let client = PhoenixClient(url: URL(string: "ws://test")!, connector: FakeConnector(socket: socket))
        try await client.connect()
        try await client.join("user:1")

        await #expect(throws: PhoenixClient.ClientError.self) {
            _ = try await client.push("user:1", event: "request", payload: [:])
        }
        #expect(await client.isConnected == false)
    }

    @Test func aSendThatNeverFinishesStillTimesOut() async throws {
        // A half-dead socket: the join goes through, then sends hang forever.
        let socket = HangingSocket()
        let client = PhoenixClient(url: URL(string: "ws://test")!, connector: HangingConnector(socket: socket),
                                   timeout: .milliseconds(100))
        try await client.connect()
        try await client.join("user:1")
        socket.hang = true
        let started = ContinuousClock.now
        await #expect(throws: PhoenixClient.ClientError.self) {
            _ = try await client.push("user:1", event: "request", payload: [:])
        }
        #expect(ContinuousClock.now - started < .seconds(2))
    }
}

/// Answers joins, then (once `hang` is set) never finishes a send.
final class HangingSocket: WebSocketConnection, @unchecked Sendable {
    let inner = FakeSocket { frame, socket in socket.reply(to: frame, status: "ok", response: [:]) }
    nonisolated(unsafe) var hang = false

    func send(_ text: String) async throws {
        if hang {
            try? await Task.sleep(for: .seconds(3600))
            return
        }
        try await inner.send(text)
    }
    func receive() async throws -> String { try await inner.receive() }
    func close() { inner.close() }
}

struct HangingConnector: WebSocketConnector {
    let socket: HangingSocket
    func connect(to url: URL) async throws -> WebSocketConnection { socket }
}
