import Foundation

/// Live typing in a note or page goes through the server to everyone else
/// with it open, as base64 changes.
extension SyncEngine {
    /// What to send for these typing changes.
    nonisolated func livePayload(_ changes: Data) -> JSONValue {
        ["data": .string(changes.base64EncodedString())]
    }

    /// The typing changes in a message from someone else (nil if it has none).
    nonisolated func liveChanges(_ payload: JSONValue) -> Data? {
        payload["data"]?.stringValue.flatMap { Data(base64Encoded: $0) }
    }
}
