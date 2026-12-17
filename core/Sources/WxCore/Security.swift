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

    /// What an iPhone or iPad calls itself when it signs in, by its model (`uname`'s machine):
    /// "iPhone 16 Pro". One that isn't in the list is an "iPhone" or an "iPad"; a simulator's
    /// machine is the Mac's.
    public static func name(model: String) -> String {
        if let name = models[model] { return name }
        return model.hasPrefix("iPhone") ? "iPhone" : model.hasPrefix("iPad") ? "iPad" : "iPhone Simulator"
    }

    /// The iPhones that run iOS 26 and later, as Xcode names them (`xcrun simctl list devicetypes -j`).
    static let models = [
        "iPhone12,1": "iPhone 11",
        "iPhone12,3": "iPhone 11 Pro",
        "iPhone12,5": "iPhone 11 Pro Max",
        "iPhone12,8": "iPhone SE (2nd generation)",
        "iPhone13,1": "iPhone 12 mini",
        "iPhone13,2": "iPhone 12",
        "iPhone13,3": "iPhone 12 Pro",
        "iPhone13,4": "iPhone 12 Pro Max",
        "iPhone14,2": "iPhone 13 Pro",
        "iPhone14,3": "iPhone 13 Pro Max",
        "iPhone14,4": "iPhone 13 mini",
        "iPhone14,5": "iPhone 13",
        "iPhone14,6": "iPhone SE (3rd generation)",
        "iPhone14,7": "iPhone 14",
        "iPhone14,8": "iPhone 14 Plus",
        "iPhone15,2": "iPhone 14 Pro",
        "iPhone15,3": "iPhone 14 Pro Max",
        "iPhone15,4": "iPhone 15",
        "iPhone15,5": "iPhone 15 Plus",
        "iPhone16,1": "iPhone 15 Pro",
        "iPhone16,2": "iPhone 15 Pro Max",
        "iPhone17,1": "iPhone 16 Pro",
        "iPhone17,2": "iPhone 16 Pro Max",
        "iPhone17,3": "iPhone 16",
        "iPhone17,4": "iPhone 16 Plus",
        "iPhone17,5": "iPhone 16e",
        "iPhone18,1": "iPhone 17 Pro",
        "iPhone18,2": "iPhone 17 Pro Max",
        "iPhone18,3": "iPhone 17",
        "iPhone18,4": "iPhone Air",
        "iPhone18,5": "iPhone 17e",
        "iPhone19,2": "iPhone 18 Pro",
        "iPhone19,3": "iPhone 18 Pro Max",
        "iPhone19,4": "iPhone Duo",
    ]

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
