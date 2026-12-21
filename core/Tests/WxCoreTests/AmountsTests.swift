import Foundation
import GRDB
import Testing
@testable import WxCore

/// The server's twin passes the same cases (`amounts_test.exs`).
struct AmountsTests {
    struct Cases: Decodable {
        struct Split: Decodable { let text: String, name: String, amount: String? }
        struct Merge: Decodable { let old: String?, new: String?, sum: String? }
        let split: [Split], merge: [Merge]
    }

    @Test func splitsAndAddsUpAsTheServerDoes() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../../fixtures/amounts.json")
        let cases = try JSONDecoder().decode(Cases.self, from: Data(contentsOf: url))
        for c in cases.split {
            let got = Amounts.split(c.text)
            #expect(got.name == c.name && got.amount == c.amount, "\(c.text): \(got)")
        }
        for c in cases.merge { #expect(Amounts.merge(c.old, c.new) == c.sum, "\(c.old ?? "-") + \(c.new ?? "-")") }
    }

    /// An app from before amounts has synced already: the update fetches its to-dos again.
    @Test func anOlderStoreFetchesItsToDosAgain() throws {
        let db = try DatabaseQueue()
        try Store.migrator.migrate(db, upTo: "v33 folders in shared folders")
        try db.write { db in
            try db.execute(sql: "INSERT INTO lists (id, revision, title, position, is_inbox) VALUES ('l1', 3, 'Groceries', 'a0', 0)")
            try db.execute(sql: """
                INSERT INTO tasks (id, revision, list_id, title, position, starred, completed, kind)
                VALUES ('t1', 7, 'l1', 'Butter', 'a0', 0, 0, 'todo')
                """)
        }
        try Store.migrator.migrate(db)
        let row = try db.read { db in try Row.fetchOne(db, sql: "SELECT revision, amount, title FROM tasks WHERE id = 't1'") }
        #expect(row?["revision"] == -1)
        #expect(row?["title"] == "Butter")
        #expect((row?["amount"] as String?) == nil)
    }
}
