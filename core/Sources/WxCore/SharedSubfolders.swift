import Foundation
import GRDB

/// A folder inside a shared folder. It groups the folder's lists and grants nothing: everyone in the
/// shared folder sees them all. The shared folder carries them, in order (`SharedFolderRecord.subfolders`),
/// and a list says which one it's in (`ListRecord.subfolderID`). The server's rules: `Wx.SubFolders`.
public struct SharedSubfolder: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var title: String
    /// Nil: right inside the shared folder.
    public var parentID: String?
    public var icon: String?
    public var color: String?

    public init(id: String, title: String, parentID: String? = nil, icon: String? = nil, color: String? = nil) {
        (self.id, self.title, self.parentID, self.icon, self.color) = (id, title, parentID, icon, color)
    }

    enum CodingKeys: String, CodingKey {
        case id, title, icon, color
        case parentID = "parent_id"
    }
}

/// The tree they make, as `Wx.SubFolders` reads it: one whose parent is gone sits right inside the shared folder.
extension [SharedSubfolder] {
    /// `id` if it's one of them, else nil (a list in one that's gone is right inside the shared folder).
    public func known(_ id: String?) -> String? { id.flatMap { id in contains { $0.id == id } ? id : nil } }

    /// The ones right inside `parent` (nil: right inside the shared folder), in order.
    public func children(of parent: String?) -> [SharedSubfolder] { filter { known($0.parentID) == parent } }

    /// `id` and the ones above it, nearest first (stops on a loop).
    public func ancestors(_ id: String?) -> [String] {
        var chain: [String] = []
        var next = id
        while let n = next, let f = first(where: { $0.id == n }), !chain.contains(n) { chain.append(n); next = f.parentID }
        return chain
    }

    /// Levels in `id` and the ones inside it (1: none inside).
    public func height(_ id: String) -> Int { 1 + (children(of: id).map { height($0.id) }.max() ?? 0) }

    /// Whether something `height` levels tall fits inside `parent` (the shared folder is a level too).
    public func fits(_ height: Int, in parent: String?) -> Bool { 1 + ancestors(parent).count + height <= Store.maxFolderDepth }

    /// "Kitchen › Recipes".
    public func path(_ id: String) -> String {
        ancestors(id).reversed().compactMap { id in first { $0.id == id }?.title }.joined(separator: " › ")
    }

    /// Every one of them, parents first.
    public func inOrder(under parent: String? = nil) -> [SharedSubfolder] {
        children(of: parent).flatMap { [$0] + inOrder(under: $0.id) }
    }

    /// Where `id` may go: not into itself, and not too deep.
    public func targets(for id: String) -> [SharedSubfolder] {
        let own = height(id)
        return inOrder().filter { fits(own, in: $0.id) && !ancestors($0.id).contains(id) }
    }
}

extension Store {
    /// The shared folder one of these is in.
    public func sharedFolder(holding subfolderID: String) throws -> SharedFolderRecord? {
        try fetchAll(SharedFolderRecord.self).first { $0.subfolders.known(subfolderID) != nil }
    }

    /// The subfolder a list is in, if it's still there.
    public func subfolder(of list: ListRecord) throws -> SharedSubfolder? {
        guard let folder = try list.sharedFolderID.flatMap({ try fetch(SharedFolderRecord.self, id: $0) }) else { return nil }
        return folder.subfolders.first { $0.id == list.subfolderID }
    }

    /// Whether I can add lists and folders to a shared folder.
    public func canFill(sharedFolder id: String) throws -> Bool {
        let mine = try myFolderMemberships().first { $0.sharedFolderID == id }
        return Roles.can(mine?.role, accepted: mine?.isAccepted == true, "write_tasks")
    }

    /// Where a private folder of mine may go among my shared folders: right inside one (`parent` nil) or in a subfolder.
    public func sharedParents(forPrivateFolder id: String) throws -> [(folder: SharedFolderRecord, parent: String?, path: String)] {
        let height = Self.folderHeight(try myFolders(), id)
        return try sidebar().flatMap { item -> [(folder: SharedFolderRecord, parent: String?, path: String)] in
            guard case .sharedFolder(let f, _, _) = item, try canFill(sharedFolder: f.id) else { return [] }
            let inside = f.subfolders.inOrder().map { (folder: f, parent: Optional($0.id), path: f.title + " › " + f.subfolders.path($0.id)) }
            return ([(folder: f, parent: nil, path: f.title)] + inside).filter { f.subfolders.fits(height, in: $0.parent) }
        }
    }
}

/// Changing them needs the server: two people changing one folder at once must not lose each other's changes.
extension SyncEngine {
    private func subfolderRequest(_ method: String, _ folderID: String, _ id: String? = nil, _ params: [String: JSONValue] = [:]) async throws {
        guard !isOffline else { throw EngineError.offline }
        try await withNetworkLock {
            let path = "/shared_folders/\(folderID)/subfolders" + (id.map { "/" + $0 } ?? "")
            try applyCommandReply(try await transport.request(method, path, .object(params)))
        }
    }

    private func changeSubfolder(_ method: String, _ id: String, _ params: [String: JSONValue] = [:]) async throws {
        guard let folder = try store.sharedFolder(holding: id) else { throw EngineError.notFound(id) }
        try await subfolderRequest(method, folder.id, id, params)
    }

    /// A new folder in a shared folder, or in one of its subfolders (`parent`). Returns its id.
    @discardableResult
    public func createSubfolder(title: String, inSharedFolder folderID: String, inside parent: String? = nil) async throws -> String {
        let id = UUIDv7.generate()
        try await subfolderRequest("POST", folderID, nil, ["id": .string(id), "title": .string(title), "parent_id": parent.map(JSONValue.string) ?? .null])
        return id
    }

    public func renameSubfolder(_ id: String, title: String) async throws {
        try await changeSubfolder("PUT", id, ["title": .string(title)])
    }

    public func setSubfolderLook(_ id: String, icon: String?, color: String?) async throws {
        guard ListIcons.isValid(icon: icon), ListIcons.isValid(color: color) else { return }
        try await changeSubfolder("PUT", id, ["icon": icon.map(JSONValue.string) ?? .null, "color": color.map(JSONValue.string) ?? .null])
    }

    /// Into another subfolder of the same shared folder, or right inside the folder (nil).
    public func moveSubfolder(_ id: String, inside parent: String?) async throws {
        try await changeSubfolder("PUT", id, ["parent_id": parent.map(JSONValue.string) ?? .null])
    }

    /// Its lists and folders move up one level.
    public func deleteSubfolder(_ id: String) async throws {
        try await changeSubfolder("DELETE", id)
    }

    /// Puts a list of a shared folder in one of its subfolders, or right inside the folder (nil).
    public func placeList(_ listID: String, inSubfolder subfolderID: String?) throws {
        try edit(ListRecord.self, listID) { $0.subfolderID = subfolderID }
    }

    /// What sharing a private folder does: what goes along, what stays (someone else's lists), and whose access changes.
    public struct ShareChange: Sendable {
        public var folders: [String]
        public var lists: [String]
        public var skipped: [String]
        public var gains: [UserRecord]
        public var loses: [UserRecord]
    }

    /// Asks the server what sharing a private folder of mine would do: on its own, or put in a shared folder (`into`).
    public func shareChange(privateFolder id: String, into folderID: String? = nil) async throws -> ShareChange {
        guard !isOffline else { throw EngineError.offline }
        // What I just changed in it counts too.
        try await sync()
        return try await withNetworkLock {
            let reply = try await transport.request("GET", "/private_folders/\(id)/share_change", .object(folderID.map { ["into": .string($0)] } ?? [:]))
            func titles(_ key: String) -> [String] { (reply[key]?.arrayValue ?? []).compactMap(\.stringValue) }
            return ShareChange(folders: titles("folders"), lists: titles("lists"), skipped: titles("skipped"),
                               gains: try UserRecord.decodeMany(reply["gains"]), loses: try UserRecord.decodeMany(reply["loses"]))
        }
    }
}
