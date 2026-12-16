import Foundation
import GRDB

/// Creates the server may have taken without our hearing back (the answer got lost, the app
/// closed). What was sent is kept from before the request until it's answered, because then:
/// - trying again sends the same thing, and the server answers with its row: edits made since
///   are merged into that (three ways, with what was sent as the base) and sent as an edit;
/// - deleting it has to be sent too: only a create that never left can simply be forgotten.
extension Store {
    struct Sent {
        var json: [String: JSONValue]
        var generation: Int
        /// An earlier try sent it: the server's row may have changed since.
        var again: Bool
    }

    static func registerSentCreatesMigration(_ migrator: inout DatabaseMigrator) {
        migrator.registerMigration("v25 sent creates") { db in
            try db.create(table: "sent_creates") { t in
                t.column("entity_type", .text).notNull()
                t.column("entity_id", .text).notNull()
                t.column("generation", .integer).notNull()
                t.column("json", .text).notNull()
                t.primaryKey(["entity_type", "entity_id"])
            }
        }
    }

    static func sent(_ db: Database, _ type: EntityType, _ id: String) throws -> Sent? {
        try Row.fetchOne(db, sql: "SELECT generation, json FROM sent_creates WHERE entity_type = ? AND entity_id = ?", arguments: [type.rawValue, id]).map { row in
            Sent(json: try JSONDecoder().decode([String: JSONValue].self, from: Data((row["json"] as String).utf8)), generation: row["generation"], again: true)
        }
    }

    /// What to send for this create: `json`, now kept; or what an earlier try sent.
    func sending(_ item: Pending, _ json: [String: JSONValue]) throws -> Sent {
        try write { db in
            if let before = try Self.sent(db, item.type, item.id) { return before }
            try db.execute(
                sql: "INSERT INTO sent_creates (entity_type, entity_id, generation, json) VALUES (?, ?, ?, ?)",
                arguments: [item.type.rawValue, item.id, item.generation, String(decoding: try JSONEncoder.wx.encode(json), as: UTF8.self)])
            return Sent(json: json, generation: item.generation, again: false)
        }
    }

    static func clearSent(_ db: Database, _ type: EntityType, _ id: String) throws {
        try db.execute(sql: "DELETE FROM sent_creates WHERE entity_type = ? AND entity_id = ?", arguments: [type.rawValue, id])
    }

    /// Whether the server has never heard of this: made here, and not sent yet.
    static func neverSent(_ db: Database, _ type: EntityType, _ id: String) throws -> Bool {
        try pending(db, type, id)?.kind == .create && sent(db, type, id) == nil
    }
}
