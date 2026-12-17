import Foundation
import GRDB

/// Private folders inside private folders. The server's rules (`Wx.Folders`): a folder goes in one of your own,
/// never in itself or in a folder inside it, and folders nest `maxDepth` levels deep at most (counting the folders
/// inside the one that moves). Deleting a folder moves the folders inside it up one level.
extension Store {
    public static let maxFolderDepth = 3

    /// My private folders by id.
    func myFolders() throws -> [String: PrivateFolderRecord] {
        guard let me = try currentUserID() else { return [:] }
        return try db.read { db in
            Dictionary(uniqueKeysWithValues: try PrivateFolderRecord.filter(Column("user_id") == me).fetchAll(db).map { ($0.id, $0) })
        }
    }

    /// `id` and the folders above it, nearest first (stops on a loop).
    static func folderAncestors(_ folders: [String: PrivateFolderRecord], _ id: String?) -> [String] {
        var chain: [String] = []
        var next = id
        while let n = next, let f = folders[n], !chain.contains(n) { chain.append(n); next = f.parentID }
        return chain
    }

    /// Levels in `id` and the folders inside it (1: none inside).
    static func folderHeight(_ folders: [String: PrivateFolderRecord], _ id: String, seen: Set<String> = []) -> Int {
        1 + (folders.values.filter { $0.parentID == id && !seen.contains($0.id) }.map { folderHeight(folders, $0.id, seen: seen.union([id])) }.max() ?? 0)
    }

    /// The folders `id` can go into (nil: a new folder), as the server's check would allow: not itself nor one
    /// inside it, and not so deep that the folders inside it would go past the limit.
    public func folderParents(for id: String?) throws -> [PrivateFolderRecord] {
        let folders = try myFolders()
        let height = id.map { Self.folderHeight(folders, $0) } ?? 1
        return folders.values.filter { candidate in
            if let id, candidate.id == id || Self.folderAncestors(folders, candidate.id).contains(id) { return false }
            return Self.folderAncestors(folders, candidate.id).count + height <= Self.maxFolderDepth
        }.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
    }

    /// The path of a folder ("Work › Clients"), for lists of folders.
    public func folderPath(_ id: String) throws -> String {
        let folders = try myFolders()
        return Self.folderAncestors(folders, id).reversed().compactMap { folders[$0]?.title }.joined(separator: " › ")
    }

    /// Whether a private folder has one of mine above it (a folder whose parent is gone sits at the top level).
    func isNested(_ folder: PrivateFolderRecord, in folders: [String: PrivateFolderRecord]) -> Bool {
        folder.parentID.map { folders[$0] != nil } ?? false
    }

    /// The folders directly inside a folder, in order, each with its lists.
    public func subfolders(of folderID: String) throws -> [(folder: PrivateFolderRecord, lists: [ListRecord])] {
        let folders = try myFolders()
        guard let me = try currentUserID() else { return [] }
        let lists = Dictionary(uniqueKeysWithValues: try db.read { try ListRecord.fetchAll($0) }.map { ($0.id, $0) })
        let mine = try db.read { try MembershipRecord.filter(Column("user_id") == me && Column("status") == "accepted").fetchAll($0) }
        return folders.values.filter { $0.parentID == folderID }.sorted { ($0.sidebarPosition, $0.id) < ($1.sidebarPosition, $1.id) }.map { f in
            (f, mine.filter { $0.privateFolderID == f.id }.sorted { ($0.sidebarPosition, $0.id) < ($1.sidebarPosition, $1.id) }.compactMap { lists[$0.listID] })
        }
    }

    /// How deep a folder is (1: top level).
    public func folderDepth(_ id: String) throws -> Int { Self.folderAncestors(try myFolders(), id).count }

    /// The last sidebar position among the folders inside `parent` (nil: the whole sidebar's last).
    func lastFolderPosition(inside parent: String?) throws -> String? {
        guard let parent else { return try lastSidebarPosition() }
        return try myFolders().values.filter { $0.parentID == parent }.map(\.sidebarPosition).max()
    }
}

extension SyncEngine {
    /// A new private folder, at the top level or inside another of mine (`parent`).
    @discardableResult
    public func createPrivateFolder(title: String, inside parent: String?) throws -> PrivateFolderRecord {
        if let parent, try !store.folderParents(for: nil).contains(where: { $0.id == parent }) {
            throw EngineError.invalid("Folders go \(Store.maxFolderDepth) levels deep at most")
        }
        var folder = PrivateFolderRecord(
            id: UUIDv7.generate(), revision: 0, userID: userID, title: title,
            sidebarPosition: try FractionalIndex.keyAfter(try store.lastFolderPosition(inside: parent)))
        folder.parentID = parent
        try store.write { db in
            try folder.insert(db)
            try Store.markPending(db, .privateFolder, folder.id, .create)
        }
        return folder
    }

    /// Moves a private folder inside another (`parent`), or to the top level (nil), at the end there.
    public func moveFolder(_ id: String, inside parent: String?) throws {
        if let parent, try !store.folderParents(for: id).contains(where: { $0.id == parent }) {
            throw EngineError.invalid(String(localized: "That folder can't go there"))
        }
        let key = try FractionalIndex.keyAfter(try store.lastFolderPosition(inside: parent))
        try edit(PrivateFolderRecord.self, id) { $0.parentID = parent; $0.sidebarPosition = key }
    }
}
