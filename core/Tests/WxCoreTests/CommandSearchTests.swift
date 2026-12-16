import Foundation
import GRDB
import Testing
@testable import WxCore

struct CommandSearchFixtures: Decodable {
    struct Case: Decodable { let query: String; let hits: [String]; let results: [String]; let sections: [[JSONValue]]? }
    let themes: [String]
    let lists: [[String]]
    let hit_pool: [String: [String]]
    let cases: [Case]
}

@Suite struct CommandSearchTests {
    @Test func theSharedFixtures() throws {
        let f = try Fixtures.load("command_search.json", as: CommandSearchFixtures.self)
        let context = CommandBar.Context(selected: nil, lists: [ListRecord(id: "l0", revision: 1, title: "Inbox", isInbox: true)], themes: f.themes, soundOn: true)
        let commands = CommandBar.commands(context)
        let lists = f.lists.map { (id: $0[0], title: $0[1]) }
        for c in f.cases {
            let hits = c.hits.map { f.hit_pool[$0]! }.map { CommandSearch.Hit(taskID: $0[0], title: $0[1], listTitle: $0[2], matched: $0[3], snippet: $0[4]) }
            let results = CommandSearch.results(c.query, commands: commands, defaults: CommandBar.defaults(context), lists: lists, hits: hits)
            #expect(results.map(\.id) == c.results, "\(c.query)")
            if let want = c.sections {
                let got = CommandBarSections.sections(query: c.query, results: results, recent: [], context: context)
                #expect(got.map(\.title) == want.map { $0[0].stringValue! }, "\(c.query)")
                #expect(got.map(\.results.count) == want.map { $0[1].intValue! }, "\(c.query)")
            }
        }
    }

    @Test func subtasksAndNotesFindTheirItem() throws {
        let store = try Store()
        try store.write { db in
            try db.execute(sql: "INSERT INTO meta (key, value) VALUES ('user_id', 'me')")
            try ListRecord(id: "l1", revision: 1, title: "Home").insert(db)
            try MembershipRecord(id: "m1", revision: 1, userID: "me", listID: "l1", role: "owner", canInvite: true, status: "accepted", invitedByID: nil, sidebarPosition: "a0", privateFolderID: nil).insert(db)
            try TaskRecord(id: "t1", revision: 1, listID: "l1", title: "Order new tiles", position: "a0").insert(db)
            try db.execute(sql: "INSERT INTO subtasks (id, revision, task_id, list_id, title, completed, position) VALUES ('s1', 1, 't1', 'l1', 'Pick a grout colour', 0, 'a0')")
        }
        let hits = store.commandHits("grout")
        #expect(hits.map(\.taskID) == ["t1"])
        #expect(hits.first?.matched == "subtask" && hits.first?.listTitle == "Home")
        #expect(store.commandHits(">grout").isEmpty)
    }
}
