/// What a list's "Delete" or "Leave" does for me, on every client: one rule.
///
/// An owner of the list (or of the shared folder it's in) deletes it for everyone.
/// Anyone else leaves: the list, when they're on it themselves; the shared folder,
/// when the folder is how they have it (people in a shared folder have its lists
/// through the folder's membership, with none of their own on the list, so leaving
/// "the list" means leaving the folder, and every list in it). Nil: nothing to offer.
public enum ListLeaving: Equatable, Sendable {
    case delete
    case leaveList(membershipID: String)
    case leaveFolder(membershipID: String, folderID: String)

    /// A membership: its id, whose it is, and its role.
    public struct Member: Equatable, Sendable {
        public var id: String
        public var userID: String
        public var role: String
        public init(id: String, userID: String, role: String) { self.id = id; self.userID = userID; self.role = role }
    }

    public static func choice(me: String, listMembers: [Member], folderID: String?, folderMembers: [Member]) -> ListLeaving? {
        let mine = listMembers.first { $0.userID == me }
        let myFolder = folderID == nil ? nil : folderMembers.first { $0.userID == me }
        if mine?.role == "owner" || myFolder?.role == "owner" { return .delete }
        if let mine { return .leaveList(membershipID: mine.id) }
        if let myFolder, let folderID { return .leaveFolder(membershipID: myFolder.id, folderID: folderID) }
        return nil
    }

    public static func choice(me: String, list: ListRecord, listMemberships: [MembershipRecord], folderMemberships: [FolderMembershipRecord]) -> ListLeaving? {
        choice(me: me, listMembers: listMemberships.map { Member(id: $0.id, userID: $0.userID, role: $0.role) },
               folderID: list.sharedFolderID, folderMembers: folderMemberships.map { Member(id: $0.id, userID: $0.userID, role: $0.role) })
    }
}
