import Foundation

/// Devices (the account's signed-in apps and CLI profiles) and the security
/// log. Both need the server.
public struct Device: Sendable, Identifiable, Equatable {
    public let id: String
    public let name: String
    public let createdAt: String?
    public let lastUsedAt: String?
}

public struct SecurityEvent: Sendable, Identifiable, Equatable {
    public let id: String
    public let kind: String
    public let text: String
    public let createdAt: String
}

extension SyncEngine {
    public func devices() async throws -> [Device] {
        guard !isOffline else { throw EngineError.offline }
        return try await withNetworkLock {
            let reply = try await transport.request("GET", "/devices", [:])
            return (reply["devices"]?.arrayValue ?? []).map {
                Device(id: $0["id"]?.stringValue ?? "", name: $0["name"]?.stringValue ?? "", createdAt: $0["created_at"]?.stringValue, lastUsedAt: $0["last_used_at"]?.stringValue)
            }
        }
    }

    /// Signs a device out: its token stops working at once.
    public func revokeDevice(_ id: String) async throws {
        guard !isOffline else { throw EngineError.offline }
        try await withNetworkLock { _ = try await transport.request("DELETE", "/devices/\(id)", [:]) }
    }

    public func securityEvents() async throws -> [SecurityEvent] {
        guard !isOffline else { throw EngineError.offline }
        return try await withNetworkLock {
            let reply = try await transport.request("GET", "/security_events", [:])
            return (reply["events"]?.arrayValue ?? []).map {
                SecurityEvent(id: $0["id"]?.stringValue ?? "", kind: $0["kind"]?.stringValue ?? "", text: $0["text"]?.stringValue ?? "", createdAt: $0["created_at"]?.stringValue ?? "")
            }
        }
    }

    /// To sign in on another device: a link (shown as a QR code, too) and a code. Using one
    /// uses up both; they last 15 minutes. `link` is nil from an older server.
    public func addDevice() async throws -> NewDevice {
        guard !isOffline else { throw EngineError.offline }
        return try await withNetworkLock {
            let reply = try await transport.request("POST", "/users/\(userID)/sign_in_code", [:])
            return NewDevice(code: reply["code"]?.stringValue ?? "", link: reply["link"]?.stringValue)
        }
    }
}

/// Settings ▸ Devices & Security ▸ Add a Device: what to open or type there.
public struct NewDevice: Sendable, Equatable {
    public let code: String
    public let link: String?

    public init(code: String, link: String?) {
        self.code = code
        self.link = link
    }
}

extension String {
    /// "2026-11-28T09:41:00.123Z" as "Nov 28, 09:41" in the local time zone.
    public var shortTimestamp: String {
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let date = iso.date(from: self) ?? ISO8601DateFormatter().date(from: self)
        return date?.formatted(.dateTime.month(.abbreviated).day().hour().minute()) ?? String(prefix(16))
    }
}
