import Foundation

/// Devices (the account's signed-in apps and CLI profiles) and the security
/// log. Both need the server.
public struct Device: Sendable, Identifiable, Equatable {
    public let id: String
    public let name: String
    public let createdAt: String?
    public let lastUsedAt: String?
    /// The one asking (false from an older server).
    public let current: Bool

    public init(id: String, name: String, createdAt: String?, lastUsedAt: String?, current: Bool) {
        self.id = id
        self.name = name
        self.createdAt = createdAt
        self.lastUsedAt = lastUsedAt
        self.current = current
    }

    /// What it is, by its name (fixtures/devices.json): an app's, a browser's or `wx`'s.
    public enum Kind: String, Sendable {
        case phone, tablet, computer, web, terminal

        /// Its SF Symbol, in Settings ▸ Account.
        public var symbol: String {
            switch self {
            case .phone: "iphone"
            case .tablet: "ipad"
            case .computer: "laptopcomputer"
            case .web: "globe"
            case .terminal: "terminal"
            }
        }
    }

    public var kind: Kind {
        // The server's names for browsers (WxWeb.Browser).
        let browsers = ["Edge", "Opera", "Firefox", "Chrome", "Safari"]
        if name == "Web" || browsers.contains(where: { name == $0 || name.hasPrefix($0 + " on ") }) { return .web }
        if name == "wx" || name.hasPrefix("wx ") { return .terminal }
        return name.contains("iPhone") ? .phone : name.contains("iPad") ? .tablet : .computer
    }

    /// When it was last used (or signed in): "Today", "Yesterday", "3 days ago".
    public func lastUsed(now: Date = Date(), calendar: Calendar = .current) -> String {
        guard let then = (lastUsedAt ?? createdAt)?.timestamp else { return "" }
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: then), to: calendar.startOfDay(for: now)).day ?? 0
        return Self.lastUsed(days: days)
    }

    static func lastUsed(days: Int) -> String {
        days <= 0 ? String(localized: "Today") : days == 1 ? String(localized: "Yesterday") : String(localized: "\(days) days ago")
    }

    /// As Settings lists them: the one you're on first, then as they came (last used first).
    public static func listed(_ devices: [Device]) -> [Device] { devices.filter(\.current) + devices.filter { !$0.current } }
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
                Device(id: $0["id"]?.stringValue ?? "", name: $0["name"]?.stringValue ?? "", createdAt: $0["created_at"]?.stringValue, lastUsedAt: $0["last_used_at"]?.stringValue,
                       current: $0["current"]?.boolValue == true)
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

/// Settings ▸ Account ▸ Add a Device: what to open or type there.
public struct NewDevice: Sendable, Equatable {
    public let code: String
    public let link: String?

    public init(code: String, link: String?) {
        self.code = code
        self.link = link
    }
}

extension String {
    /// The server's times, with fractions of a second or without.
    var timestamp: Date? {
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return iso.date(from: self) ?? ISO8601DateFormatter().date(from: self)
    }

    /// "2026-11-28T09:41:00.123Z" as "Nov 28, 09:41" in the local time zone.
    public var shortTimestamp: String {
        timestamp?.formatted(.dateTime.month(.abbreviated).day().hour().minute()) ?? String(prefix(16))
    }
}
