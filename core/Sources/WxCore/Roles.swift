import Foundation

/// Sharing roles, the same rules as the server's `Wx.Permissions` (both pass
/// `fixtures/roles.json`). The apps use these to decide what to show; the
/// server decides what's allowed.
///
/// - owner ("Owner"): everything; the only one who deletes the list or folder,
///   changes or removes an owner, or makes someone owner.
/// - admin ("Can edit and invite"): an editor who also invites (as admin or
///   less), makes invite links, and changes or removes anyone but an owner.
/// - editor ("Can edit"), commenter ("Can comment"), viewer ("Can view").
///
/// An editor with `can_invite` set (older rows) may still invite, as editor or less.
public enum Roles {
    /// Every role, most access first.
    public static let all = ["owner", "admin", "editor", "commenter", "viewer"]

    /// The roles a sharing panel offers, most access first (owner isn't one: it's not given there).
    public static let choosable = ["admin", "editor", "commenter", "viewer"]

    /// Roles your own agent can be added with.
    public static let forAgents = ["editor", "commenter", "viewer"]

    /// What the apps call a role.
    public static func title(_ role: String) -> String {
        switch role {
        case "owner": String(localized: "Owner")
        case "admin": String(localized: "Can edit and invite")
        case "editor": String(localized: "Can edit")
        case "commenter": String(localized: "Can comment")
        case "viewer": String(localized: "Can view")
        default: role
        }
    }

    static let capabilities: [String: Set<String>] = [
        "owner": ["read", "comment", "write_tasks", "rename", "invite", "manage_members", "delete"],
        "admin": ["read", "comment", "write_tasks", "rename", "invite", "manage_members", "leave"],
        "editor": ["read", "comment", "write_tasks", "rename", "leave"],
        "commenter": ["read", "comment", "leave"],
        "viewer": ["read", "leave"],
    ]

    /// Whether an accepted membership with `role` (and `canInvite`) may do `action`
    /// (read, comment, write_tasks, rename, invite, manage_members, delete, leave).
    /// A pending membership may do nothing: pass `accepted: false`.
    public static func can(_ role: String?, canInvite: Bool = false, accepted: Bool = true, _ action: String) -> Bool {
        guard let role, accepted else { return false }
        if role == "editor", canInvite, action == "invite" { return true }
        return capabilities[role]?.contains(action) ?? false
    }

    /// Whether someone may invite people at all.
    public static func canInvite(_ role: String?, canInvite: Bool = false, accepted: Bool = true) -> Bool {
        can(role, canInvite: canInvite, accepted: accepted, "invite")
    }

    /// Whether someone may give `granted` to someone else: inviting, invite links, or changing a role.
    public static func canGrant(_ role: String?, canInvite: Bool = false, accepted: Bool = true, _ granted: String) -> Bool {
        switch granted {
        case "owner": role == "owner" && can(role, accepted: accepted, "delete")
        case "admin": can(role, accepted: accepted, "manage_members")
        case "editor", "commenter", "viewer": can(role, canInvite: canInvite, accepted: accepted, "invite")
        default: false
        }
    }

    /// The `choosable` roles someone may give, most access first.
    public static func grantable(by role: String?, canInvite: Bool = false, accepted: Bool = true) -> [String] {
        choosable.filter { canGrant(role, canInvite: canInvite, accepted: accepted, $0) }
    }

    /// Whether someone may change or remove another member whose role is `target`:
    /// owners anyone's, admins anyone's but an owner's. Never your own (check that first).
    public static func canManage(_ role: String?, accepted: Bool = true, target: String) -> Bool {
        can(role, accepted: accepted, "manage_members") && (role == "owner" || target != "owner")
    }
}

extension MembershipRecord {
    /// This membership's own rights (`Roles`), for what the sharing panel shows.
    public var mayInvite: Bool { Roles.canInvite(role, canInvite: canInvite, accepted: isAccepted) }
    public var grantableRoles: [String] { Roles.grantable(by: role, canInvite: canInvite, accepted: isAccepted) }
    public func mayManage(_ other: MembershipRecord) -> Bool { other.userID != userID && Roles.canManage(role, accepted: isAccepted, target: other.role) }
}

extension FolderMembershipRecord {
    public var mayInvite: Bool { Roles.canInvite(role, canInvite: canInvite, accepted: isAccepted) }
    public var grantableRoles: [String] { Roles.grantable(by: role, canInvite: canInvite, accepted: isAccepted) }
    public func mayManage(_ other: FolderMembershipRecord) -> Bool { other.userID != userID && Roles.canManage(role, accepted: isAccepted, target: other.role) }
}
