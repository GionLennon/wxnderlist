import Foundation

/// Invite links for lists and shared folders (online-only, like sharing by
/// email): an owner or admin makes one with a role, changes the role, turns it off or
/// replaces it; anyone signed in joins with it.
public struct InviteLink: Equatable, Sendable {
    public let id: String
    public let role: String
    public let url: String
    public let token: String

    init?(_ json: JSONValue?) {
        guard let json, let id = json["id"]?.stringValue, let url = json["url"]?.stringValue, let token = json["token"]?.stringValue else { return nil }
        self.id = id
        self.role = json["role"]?.stringValue ?? "editor"
        self.url = url
        self.token = token
    }

    /// The token in an invite link (".../join/<token>"), or the text itself if it's a bare token.
    public static func token(in text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let range = trimmed.range(of: "/join/") {
            let token = trimmed[range.upperBound...].prefix { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }
            return token.isEmpty ? nil : String(token)
        }
        return trimmed.range(of: #"^[A-Za-z0-9_-]{16,}$"#, options: .regularExpression) != nil ? trimmed : nil
    }
}

public enum InviteTarget: Sendable, Equatable {
    case list(String)
    case folder(String)

    public var isFolder: Bool { if case .folder = self { true } else { false } }

    var params: [String: JSONValue] {
        switch self {
        case .list(let id): ["list_id": .string(id)]
        case .folder(let id): ["shared_folder_id": .string(id)]
        }
    }
}

extension SyncEngine {
    /// The live invite link, or nil. Throws (403) for someone who isn't an owner or admin.
    public func inviteLink(_ target: InviteTarget) async throws -> InviteLink? {
        guard !isOffline else { throw EngineError.offline }
        return InviteLink(try await withNetworkLock { try await transport.request("GET", "/invite_links", .object(target.params)) }["link"])
    }

    /// Makes a new link (the old one stops working).
    public func makeInviteLink(_ target: InviteTarget, role: String = "editor") async throws -> InviteLink? {
        guard !isOffline else { throw EngineError.offline }
        var params = target.params
        params["role"] = .string(role)
        let body = JSONValue.object(params)
        return InviteLink(try await withNetworkLock { try await transport.request("POST", "/invite_links", body) }["link"])
    }

    public func setInviteLinkRole(_ linkID: String, role: String) async throws -> InviteLink? {
        guard !isOffline else { throw EngineError.offline }
        return InviteLink(try await withNetworkLock { try await transport.request("PUT", "/invite_links/\(linkID)", ["role": .string(role)]) }["link"])
    }

    public func turnOffInviteLink(_ linkID: String) async throws {
        guard !isOffline else { throw EngineError.offline }
        _ = try await withNetworkLock { try await transport.request("DELETE", "/invite_links/\(linkID)", [:]) }
    }

    /// Owners: everyone else leaves (each removal syncs like any other) and
    /// the invite link turns off. The removals work offline; the link needs
    /// the server, so offline it stays until you stop sharing again.
    public func stopSharing(_ target: InviteTarget) async throws {
        switch target {
        case .list(let id):
            for m in try store.memberships(ofList: id) where m.userID != userID { try removeMembership(m.id) }
        case .folder(let id):
            for m in try store.memberships(ofFolder: id) where m.userID != userID { try removeFolderMembership(m.id) }
        }
        if !isOffline, let link = try await inviteLink(target) { try await turnOffInviteLink(link.id) }
    }

    /// Joins with an invite link (or its token); the list or folder arrives with the sync that follows.
    @discardableResult
    public func join(inviteLink text: String) async throws -> InviteTarget {
        guard !isOffline else { throw EngineError.offline }
        guard let token = InviteLink.token(in: text) else { throw EngineError.invalid(String(localized: "That isn't an invite link")) }
        let reply = try await withNetworkLock { try await transport.request("POST", "/invite_links/join", ["token": .string(token)]) }
        try await sync()
        if let id = reply["joined"]?["list_id"]?.stringValue { return .list(id) }
        if let id = reply["joined"]?["shared_folder_id"]?.stringValue { return .folder(id) }
        throw EngineError.notFound("invite")
    }
}
