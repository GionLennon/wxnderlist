import Foundation
import Testing
@testable import WxCore

/// Parts of an app that need the connection at the same moment (at launch: the first sync and the
/// in-use state) share one. With two, the second replaces the first, and whoever waits for an
/// answer on the first waits until it times out.
struct ConnectOnceTests {
    /// Connections that open only when the door does, so everyone asks while one is opening.
    final class SlowServer: WebSocketConnector, @unchecked Sendable {
        let server = SocketServer()
        let door = Door()
        let asked = Events()
        func connect(to url: URL) async throws -> WebSocketConnection {
            await asked.add("connect")
            await door.wait()
            return try await server.connect(to: url)
        }
    }

    func eventually(_ condition: @Sendable () async -> Bool) async -> Bool {
        for _ in 0..<300 {
            if await condition() { return true }
            try? await Task.sleep(for: .milliseconds(10))
        }
        return false
    }

    func transport(_ connector: WebSocketConnector) -> SocketTransport {
        SocketTransport(baseURL: URL(string: "http://test")!, token: "t", userID: "me", connector: connector)
    }

    @Test func everyoneAskingAtOnceSharesOneConnectionAndOneJoin() async throws {
        let slow = SlowServer()
        let transport = transport(slow)
        let started = ContinuousClock.now
        try await withThrowingTaskGroup(of: Void.self) { group in
            for _ in 0..<20 { group.addTask { _ = try await transport.request("GET", "/root", [:]) } }
            #expect(await eventually { await !slow.asked.all.isEmpty })
            try await Task.sleep(for: .milliseconds(50))
            await slow.door.openUp()
            try await group.waitForAll()
        }
        #expect(slow.server.connections == 1)
        #expect(slow.server.joins == ["user:me"])
        #expect(slow.server.roots == 20)
        #expect(ContinuousClock.now - started < .seconds(5))
    }

    @Test func withoutAWaitToo() async throws {
        // The same on a connection that opens at once: the order is whatever it happens to be.
        for _ in 0..<50 {
            let server = SocketServer()
            let transport = transport(server)
            try await withThrowingTaskGroup(of: Void.self) { group in
                for _ in 0..<8 { group.addTask { _ = try await transport.request("GET", "/root", [:]) } }
                try await group.waitForAll()
            }
            #expect(server.connections == 1 && server.joins == ["user:me"])
        }
    }

    @Test func theClientItselfOpensOne() async throws {
        let slow = SlowServer()
        let client = PhoenixClient(url: URL(string: "ws://test")!, connector: slow)
        async let one: Void = client.connect()
        async let two: Void = client.connect()
        #expect(await eventually { await !slow.asked.all.isEmpty })
        try await Task.sleep(for: .milliseconds(50))
        await slow.door.openUp()
        _ = try await (one, two)
        #expect(slow.server.connections == 1)
    }

    @Test func disconnectingWhileItOpensClosesItAndTheNextOneIsFresh() async throws {
        let slow = SlowServer()
        let transport = transport(slow)
        let first = Task { try await transport.request("GET", "/root", [:]) }
        #expect(await eventually { await slow.asked.all.count == 1 })
        await transport.disconnect()
        await slow.door.openUp()
        await #expect(throws: PhoenixClient.ClientError.closed) { _ = try await first.value }
        #expect(await !transport.isConnected)
        _ = try await transport.request("GET", "/root", [:])
        #expect(await transport.isConnected)
        #expect(slow.server.connections == 2 && slow.server.joins == ["user:me"])
    }

    @Test func aFailedConnectionFailsEveryoneWaitingAndTheNextTryWorks() async throws {
        final class Failing: WebSocketConnector, @unchecked Sendable {
            let slow = SlowServer()
            nonisolated(unsafe) var fails = true
            func connect(to url: URL) async throws -> WebSocketConnection {
                let socket = try await slow.connect(to: url)
                if fails { throw URLError(.cannotConnectToHost) }
                return socket
            }
        }
        let failing = Failing()
        let transport = transport(failing)
        let tries = (0..<5).map { _ in Task { try await transport.request("GET", "/root", [:]) } }
        #expect(await eventually { await !failing.slow.asked.all.isEmpty })
        await failing.slow.door.openUp()
        for task in tries { await #expect(throws: URLError.self) { _ = try await task.value } }
        failing.fails = false
        _ = try await transport.request("GET", "/root", [:])
        #expect(await transport.isConnected)
    }
}
