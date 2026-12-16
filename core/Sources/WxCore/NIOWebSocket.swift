import Foundation

/// The WebSocket each platform connects with: URLSession's on the Mac and iPhone; on Linux,
/// SwiftNIO's (websocket-kit), since Linux's URLSession WebSocket now and then loses a reply
/// (docs/linux.md).
public func defaultWebSocketConnector() -> WebSocketConnector {
    #if canImport(WebSocketKit)
    NIOWebSocketConnector()
    #else
    URLSessionWebSocketConnector()
    #endif
}

#if canImport(WebSocketKit)
import NIOCore
import NIOPosix
import WebSocketKit

/// SwiftNIO's WebSocket (Linux). Every connection shares NIO's event loops (one per core).
public struct NIOWebSocketConnector: WebSocketConnector {
    let group: EventLoopGroup

    public init(group: EventLoopGroup = MultiThreadedEventLoopGroup.singleton) { self.group = group }

    public func connect(to url: URL) async throws -> WebSocketConnection {
        let configuration = WebSocketClient.Configuration(maxFrameSize: 64 * 1024 * 1024)
        // The socket is handed over in onUpgrade, which can come just after the connect future
        // succeeds: wait for the socket itself (reading it when the future completed found nil
        // now and then, a "closed" on a slow first connection). A failed connect fails it.
        return try await withCheckedThrowingContinuation { continuation in
            let once = Once()
            WebSocket.connect(to: url.absoluteString, configuration: configuration, on: group) { socket in
                let connection = NIOWebSocket(socket)
                if once.claim() { continuation.resume(returning: connection) } else { connection.close() }
            }.whenFailure { error in
                if once.claim() { continuation.resume(throwing: error) }
            }
        }
    }

    /// True for the first caller only.
    final class Once: @unchecked Sendable {
        let lock = NSLock()
        var claimed = false
        func claim() -> Bool { lock.withLock { defer { claimed = true }; return !claimed } }
    }
}

final class NIOWebSocket: WebSocketConnection, @unchecked Sendable {
    let socket: WebSocket
    let incoming: AsyncStream<String>

    init(_ socket: WebSocket) {
        self.socket = socket
        let (stream, continuation) = AsyncStream<String>.makeStream()
        incoming = stream
        // Set up on the socket's event loop, before any frame can arrive.
        socket.onText { _, text in continuation.yield(text) }
        socket.onBinary { _, buffer in continuation.yield(String(buffer: buffer)) }
        socket.onClose.whenComplete { _ in continuation.finish() }
    }

    func send(_ text: String) async throws {
        let promise = socket.eventLoop.makePromise(of: Void.self)
        socket.send(text, promise: promise)
        try await promise.futureResult.get()
    }

    func receive() async throws -> String {
        // One reader (PhoenixClient's read loop), one message at a time.
        var iterator = incoming.makeAsyncIterator()
        guard let next = await iterator.next() else { throw PhoenixClient.ClientError.closed }
        return next
    }

    func close() { _ = socket.close() }
}
#endif
