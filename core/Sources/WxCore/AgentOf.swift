import Foundation

extension UserRecord {
    /// Under an agent's name: whose it is ("Ann's agent"), so people sharing
    /// a list can tell. Nil for a person. The web says the same (AppLive).
    public func agentOf(ownerName: String?) -> String? {
        guard isAgent else { return nil }
        let first = ownerName?.split(separator: " ").first.map(String.init) ?? ""
        return first.isEmpty ? "an agent" : "\(first)'s agent"
    }

    /// On one line (a menu): "Claude (Ann's agent)", or just the name for a person.
    public func nameWithOwner(ownerName: String?) -> String {
        agentOf(ownerName: ownerName).map { "\(name) (\($0))" } ?? name
    }
}

extension Store {
    /// Whose agent a member is ("Ann's agent"), from the owner's synced name; nil for a person.
    public func agentOf(_ userID: String) -> String? {
        guard let user = try? fetch(UserRecord.self, id: userID), user.isAgent else { return nil }
        let owner = user.ownerID.flatMap { try? fetch(UserRecord.self, id: $0) }
        return user.agentOf(ownerName: owner?.name)
    }
}

/// A member's name as every client draws it: the name, then for an agent whose it is
/// (its owner's first name) in a dimmer font: "Claude for Wx" + dim "Ann". The web
/// says the same (Wx.MemberName); the cases are in fixtures/member-names.json.
public struct MemberName: Equatable, Sendable {
    /// The name (trimmed).
    public let name: String
    /// Whose agent it is, drawn after the name in the secondary colour; nil for a person, an
    /// agent whose owner you can't see, or one whose name already names its owner.
    public let owner: String?
    /// What VoiceOver and aria-label say: "Claude for Wx, Ann's agent".
    public let spoken: String

    /// On one line where nothing can be dimmer (a tooltip, a sentence): "Claude for Wx (Ann)".
    public var plain: String { owner.map { "\(name) (\($0))" } ?? name }

    public init(name: String, isAgent: Bool, ownerName: String?) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        self.name = name
        guard isAgent else { owner = nil; spoken = name; return }
        let first = ownerName?.split(whereSeparator: \.isWhitespace).first.map(String.init)
        guard let first else { owner = nil; spoken = "\(name), an agent"; return }
        let words = name.lowercased().split { !$0.isLetter && !$0.isNumber }
        owner = words.contains(Substring(first.lowercased())) ? nil : first
        spoken = "\(name), \(first)'s agent"
    }
}

extension UserRecord {
    /// This member's name as drawn, given its owner's name (for an agent).
    public func memberName(ownerName: String?) -> MemberName { MemberName(name: name, isAgent: isAgent, ownerName: ownerName) }
}

extension Store {
    /// A member's name as drawn ("Claude for Wx" + dim "Ann"), from the synced users; nil if unknown.
    public func memberName(_ userID: String?) -> MemberName? {
        guard let userID, let user = (try? fetch(UserRecord.self, id: userID)) ?? nil else { return nil }
        let owner = user.isAgent ? user.ownerID.flatMap { (try? fetch(UserRecord.self, id: $0)) ?? nil } : nil
        return user.memberName(ownerName: owner?.name)
    }

    /// Whose agent a member is, as drawn after its name ("Ann"); nil for a person.
    public func agentOwner(_ userID: String?) -> String? { memberName(userID)?.owner }
}
