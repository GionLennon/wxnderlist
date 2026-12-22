import Foundation
import GRDB

/// A link on a to-do: a web page, an email (`message://<Message-ID>`, which
/// opens it in Mail wherever it's filed) or any address, with what the page
/// said about itself when it was added: title, description, image and site.
/// A snapshot of the page, when there is one, is a file on the same to-do.
/// Not to be confused with `ItemLinkRecord` (two items linked to each other).
public struct LinkRecord: SyncRecord {
    public static let entityType = EntityType.link
    public static let databaseTableName = "links"
    public static let editableFields = ["url", "title", "description", "image_url", "site_name", "snapshot_file_id", "position"]
    public var id: String
    public var revision: Int
    /// When the server made it and last changed it (its clock, ISO 8601; never edited here).
    /// Nil until the server has answered, and on rows saved before v20.
    public var createdAt: String? = nil
    public var updatedAt: String? = nil
    public var taskID: String
    public var listID: String
    public var url: String
    public var title: String?
    public var description: String?
    public var imageURL: String?
    public var siteName: String?
    public var snapshotFileID: String?
    public var position: String
    public var createdByID: String?

    public init(id: String, revision: Int, taskID: String, listID: String, url: String, title: String? = nil, description: String? = nil,
                imageURL: String? = nil, siteName: String? = nil, snapshotFileID: String? = nil, position: String, createdByID: String?) {
        self.id = id
        self.revision = revision
        self.taskID = taskID
        self.listID = listID
        self.url = url
        self.title = title
        self.description = description
        self.imageURL = imageURL
        self.siteName = siteName
        self.snapshotFileID = snapshotFileID
        self.position = position
        self.createdByID = createdByID
    }

    enum CodingKeys: String, CodingKey {
        case createdAt = "created_at"
        case updatedAt = "updated_at"
        case id, revision, url, title, description, position
        case taskID = "task_id"
        case listID = "list_id"
        case imageURL = "image_url"
        case siteName = "site_name"
        case snapshotFileID = "snapshot_file_id"
        case createdByID = "created_by_id"
    }

    /// A web page (drawn as a tile with its preview on a page); other addresses are rows.
    public var isWeb: Bool { ["http", "https"].contains(URL(string: url)?.scheme?.lowercased() ?? "") }

    /// What to call it: its title, else (an email) "Email", else the address without its scheme.
    public var label: String {
        if let title, !title.trimmingCharacters(in: .whitespaces).isEmpty { return title }
        if isEmail { return String(localized: "Email") }
        return Self.shortAddress(url)
    }

    /// An email in Mail (opens it wherever it's filed).
    public var isEmail: Bool { url.lowercased().hasPrefix("message:") }

    /// The symbol for it: an envelope for an email, @ for an address to write to, a globe for the rest.
    public var symbol: String {
        if isEmail { return "envelope" }
        if url.lowercased().hasPrefix("mailto:") { return "at" }
        return "globe"
    }

    /// "example.com/grout" for "https://www.example.com/grout".
    public static func shortAddress(_ url: String) -> String {
        var s = url
        for prefix in ["https://", "http://", "mailto:"] where s.lowercased().hasPrefix(prefix) { s = String(s.dropFirst(prefix.count)) }
        if s.lowercased().hasPrefix("www.") { s = String(s.dropFirst(4)) }
        while s.hasSuffix("/") { s.removeLast() }
        return s
    }

    /// Mail's link to a message by its Message-ID ("<abc@example.com>" or bare):
    /// `message://%3Cabc@example.com%3E` opens it wherever it's filed.
    public static func mailURL(messageID: String) -> String {
        var id = messageID.trimmingCharacters(in: .whitespacesAndNewlines)
        if id.hasPrefix("<") { id.removeFirst() }
        if id.hasSuffix(">") { id.removeLast() }
        var allowed = CharacterSet.urlPathAllowed
        allowed.remove(charactersIn: "<>%/?#")
        return "message://%3C" + (id.addingPercentEncoding(withAllowedCharacters: allowed) ?? id) + "%3E"
    }

    /// Whether a string is an address a link can hold (a scheme, and not a script
    /// or a file on one computer).
    public static func isAddress(_ s: String) -> Bool {
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        guard t.range(of: "^[A-Za-z][A-Za-z0-9+.-]{1,31}:", options: .regularExpression) != nil, !t.contains(" ") else { return false }
        let lower = t.lowercased()
        return !(lower.hasPrefix("javascript:") || lower.hasPrefix("data:") || lower.hasPrefix("vbscript:") || lower.hasPrefix("file:"))
    }
}

extension Store {
    static func registerLinksMigration(_ migrator: inout DatabaseMigrator) {
        migrator.registerMigration("v15 links") { db in
            try db.create(table: "links") { t in
                t.primaryKey("id", .text)
                t.column("revision", .integer).notNull()
                t.column("task_id", .text).notNull().indexed()
                t.column("list_id", .text).notNull().indexed()
                t.column("url", .text).notNull()
                t.column("title", .text)
                t.column("description", .text)
                t.column("image_url", .text)
                t.column("site_name", .text)
                t.column("snapshot_file_id", .text)
                t.column("position", .text).notNull()
                t.column("created_by_id", .text)
            }
        }
    }

    /// A to-do's links in order (position, then id: bytewise, as everywhere).
    public func links(forTask taskID: String) throws -> [LinkRecord] {
        try read { db in
            try LinkRecord.fetchAll(db, sql: "SELECT * FROM links WHERE task_id = ? ORDER BY position COLLATE BINARY, id", arguments: [taskID])
        }
    }

}

extension SyncEngine {
    /// Adds a link at the end of a to-do's links. `url` must be an address
    /// (https:, message:, mailto:…); the rest is what the page said about itself.
    @discardableResult
    public func addLink(to taskID: String, url: String, title: String? = nil, description: String? = nil,
                        imageURL: String? = nil, siteName: String? = nil, snapshotFileID: String? = nil, id: String = UUIDv7.generate()) throws -> LinkRecord {
        let task = try task(taskID)
        let url = url.trimmingCharacters(in: .whitespacesAndNewlines)
        guard LinkRecord.isAddress(url) else { throw EngineError.invalid(String(localized: "That isn't an address (it needs https:, message:, mailto:…)")) }
        let ordered = try store.links(forTask: taskID).map { (id: $0.id, key: $0.position) }
        let position = try Self.key(for: .bottom, moving: id, among: ordered)
        let clean = { (s: String?) in s.flatMap { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : $0.trimmingCharacters(in: .whitespacesAndNewlines) } }
        let link = LinkRecord(id: id, revision: 0, taskID: task.id, listID: task.listID, url: url, title: clean(title), description: clean(description),
                              imageURL: clean(imageURL), siteName: clean(siteName), snapshotFileID: snapshotFileID, position: position, createdByID: userID)
        try insertNew(link)
        return link
    }

    /// Fills in what a page said about itself (fetched after it was added).
    public func describeLink(_ id: String, title: String?, description: String?, imageURL: String?, siteName: String?) throws {
        try edit(LinkRecord.self, id) { link in
            if link.title == nil, let title, !title.isEmpty { link.title = title }
            if link.description == nil { link.description = description }
            if link.imageURL == nil { link.imageURL = imageURL }
            if link.siteName == nil { link.siteName = siteName }
        }
    }

    public func renameLink(_ id: String, title: String) throws {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        try edit(LinkRecord.self, id) { $0.title = title.isEmpty ? nil : title }
    }

    /// A link's address changed (Edit Address…). An address on its own is read as it would be on a
    /// page (`example.com` is https:, `ann@example.com` mailto:). What the old page said about
    /// itself goes (its title, description, image, site and snapshot): `describeFromPage` fills it in again.
    /// The same address: nothing changes.
    public func editLinkAddress(_ id: String, url: String) throws {
        let trimmed = url.trimmingCharacters(in: .whitespacesAndNewlines)
        let url = PageText.linkLine(trimmed) ?? trimmed
        guard LinkRecord.isAddress(url) else { throw EngineError.invalid("That isn't an address (it needs https:, message:, mailto:…)") }
        guard let link = try store.fetch(LinkRecord.self, id: id), link.url != url else { return }
        try edit(LinkRecord.self, id) { link in
            link.url = url
            link.title = nil
            link.description = nil
            link.imageURL = nil
            link.siteName = nil
            link.snapshotFileID = nil
        }
    }

    public func deleteLink(_ id: String) throws {
        try deleteEntity(LinkRecord.self, id)
    }

    /// Fills a web link in from its page (title, description, image, site),
    /// read on this device.
    /// Only what's still empty is filled; an email or a failed fetch changes nothing.
    public func describeFromPage(_ id: String) async {
        guard let link = try? store.fetch(LinkRecord.self, id: id), let url = URL(string: link.url),
              ["http", "https"].contains(url.scheme?.lowercased() ?? "") else { return }
        let found = await LinkPreviews.shared.preview(link.url)
        let host = url.host.map { $0.hasPrefix("www.") ? String($0.dropFirst(4)) : $0 }
        guard found.preview.title != nil || found.preview.description != nil || found.preview.image != nil else { return }
        try? describeLink(id, title: found.preview.title, description: found.preview.description,
                          imageURL: found.preview.image?.absoluteString, siteName: host)
    }
}
