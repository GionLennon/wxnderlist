import Foundation
import GRDB

extension Store {
    /// "People you work with": everyone you share another list or shared folder
    /// with (not agents), who isn't in this one yet, by name. One tap invites.
    public func peopleYouWorkWith(notIn target: InviteTarget) throws -> [UserRecord] {
        try read { db in
            let me = try String.fetchOne(db, sql: "SELECT value FROM meta WHERE key = 'user_id'") ?? ""
            let coMembers = Set(try String.fetchAll(db, sql: """
                SELECT user_id FROM list_memberships WHERE status = 'accepted'
                UNION SELECT user_id FROM folder_memberships WHERE status = 'accepted'
                """))
            let already: Set<String>
            switch target {
            case .list(let id): already = Set(try String.fetchAll(db, sql: "SELECT user_id FROM list_memberships WHERE list_id = ?", arguments: [id]))
            case .folder(let id): already = Set(try String.fetchAll(db, sql: "SELECT user_id FROM folder_memberships WHERE shared_folder_id = ?", arguments: [id]))
            }
            return try UserRecord.fetchAll(db, keys: Array(coMembers.subtracting(already).subtracting([me])))
                .filter { !$0.isAgent && !$0.email.isEmpty }
                .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        }
    }
}
