import Foundation
import Testing
@testable import WxCore

@Suite struct CommandBarTests {
    let inbox = ListRecord(id: "l0", revision: 1, title: "Inbox", isInbox: true)
    let groceries = ListRecord(id: "l1", revision: 1, title: "Groceries")
    let garden = ListRecord(id: "l2", revision: 1, title: "Garden")
    let milk = TaskRecord(id: "t1", revision: 1, listID: "l1", title: "Milk", position: "a0")

    func context(_ task: TaskRecord?, here: String? = nil) -> CommandBar.Context {
        CommandBar.Context(selected: task, lists: [inbox, groceries, garden], themes: ["Mint", "Nord"], soundOn: true, here: here)
    }

    @Test func everyWordMustMatchAndMovesSkipTheOwnList() {
        let commands = CommandBar.commands(context(milk))
        #expect(CommandBar.matches("move gar", in: commands).map(\.id) == ["move:l2"])
        #expect(CommandBar.matches("move groc", in: commands).isEmpty)
        #expect(CommandBar.matches("theme nord", in: commands).map(\.id) == ["theme:Nord"])
    }

    @Test func onlyToDosCompleteOrIndentAndPagesTurnIntoToDos() {
        var page = milk
        page.kind = .page
        let ids = CommandBar.commands(context(page)).map(\.id)
        #expect(!ids.contains("complete") && !ids.contains("indent") && ids.contains("totodo"))
        let none = CommandBar.commands(context(nil)).map(\.id)
        #expect(none.first == "new-todo" && !none.contains("delete") && !none.contains("drill:move"))
    }

    @Test func theEmptyBarSkipsRareCommandsButTheyCanBeTyped() {
        let shown = CommandBar.defaults(context(milk)).map(\.id)
        for rare in ["rename", "quicklook", "link", "sidebar", "help", "sound", "drill:theme"] {
            #expect(!shown.contains("command:" + rare), "\(rare)")
            #expect(!CommandBar.matches(rare == "drill:theme" ? "theme" : rare == "quicklook" ? "quick look" : rare == "help" ? "shortcuts" : rare == "link" ? "link to" : rare, in: CommandBar.commands(context(milk))).isEmpty, "\(rare)")
        }
        #expect(!shown.contains { $0.hasPrefix("command:theme:") || $0.hasPrefix("command:move:") })
    }

    @Test func somethingNewGoesToTheOpenListElseTheInbox() {
        #expect(context(nil, here: "list:l2").addTo?.title == "Garden")
        #expect(context(nil, here: "smart:today").addTo?.isInbox == true)
        #expect(context(nil).addTo?.isInbox == true)
    }

    @Test func aDrillInsDueChoicesOfferNoneOnlyWhenThereIsADate() {
        #expect(CommandBar.drill("due", context(milk)).map(\.id) == ["due-today", "due-tomorrow", "due-next-week", "due-pick"])
        var due = milk
        due.dueDate = "2026-12-14"
        #expect(CommandBar.drill("due", context(due)).last?.id == "due-none")
        #expect(CommandBar.drill("due", context(nil)).isEmpty && CommandBar.drill("nope", context(nil)).isEmpty)
        #expect(CommandBar.drillTitle("move") == "Move to")
    }
}


struct CommandBarFixtures: Decodable {
    struct Selected: Decodable { let title: String; let kind: String; let completed: Bool; let starred: Bool; let due: String? }
    struct Case: Decodable {
        let selected: Selected?; let here: String?; let clipboard: String?; let sound_on: Bool?
        let query: String; let ids: [String]; let labels: [String]
    }
    struct Default: Decodable {
        let selected: Selected?; let here: String?; let clipboard: String?; let recent_lists: [String]; let add_to: String; let results: [String]
    }
    struct Drill: Decodable { let drill: String; let selected: Selected?; let appearance: String?; let font: String?; let ids: [String]; let labels: [String]; let hints: [String]? }
    let lists: [[JSONValue]]
    let themes: [String]
    let cases: [Case]
    let defaults: [Default]
    let drills: [Drill]
}

@Suite struct CommandBarFixtureTests {
    func load() throws -> (CommandBarFixtures, [ListRecord]) {
        let f = try Fixtures.load("command_bar.json", as: CommandBarFixtures.self)
        return (f, f.lists.map { ListRecord(id: $0[0].stringValue!, revision: 1, title: $0[1].stringValue!, isInbox: $0[2].boolValue!) })
    }

    func task(_ s: CommandBarFixtures.Selected?) -> TaskRecord? {
        s.map { s in
            var t = TaskRecord(id: "t1", revision: 1, listID: "l1", title: s.title, position: "a0", starred: s.starred, completed: s.completed)
            t.kind = TaskRecord.Kind(rawValue: s.kind)!
            t.dueDate = s.due
            return t
        }
    }

    @Test func typedQueries() throws {
        let (f, lists) = try load()
        for c in f.cases {
            let context = CommandBar.Context(selected: task(c.selected), lists: lists, themes: f.themes, soundOn: c.sound_on ?? true,
                                             here: c.here, clipboardURL: c.clipboard)
            let shown = CommandBar.matches(c.query, in: CommandBar.commands(context))
            #expect(shown.map(\.id) == c.ids, "\(c.query)")
            #expect(shown.map(\.label) == c.labels, "\(c.query)")
        }
    }

    @Test func theEmptyBar() throws {
        let (f, lists) = try load()
        for c in f.defaults {
            let context = CommandBar.Context(selected: task(c.selected), lists: lists, themes: f.themes, soundOn: true,
                                             here: c.here, clipboardURL: c.clipboard, recentLists: c.recent_lists)
            #expect(CommandBar.defaults(context).map(\.id) == c.results, "\(c.here ?? "")")
            #expect(context.addTo.map(CommandBar.name) == c.add_to)
        }
    }

    @Test func drillIns() throws {
        let (f, lists) = try load()
        for d in f.drills {
            let context = CommandBar.Context(selected: task(d.selected), lists: lists, themes: f.themes, soundOn: true,
                                             appearance: d.appearance ?? "system", font: d.font ?? "theme")
            let shown = CommandBar.drill(d.drill, context)
            #expect(shown.map(\.id) == d.ids, "\(d.drill)")
            #expect(shown.map(\.label) == d.labels, "\(d.drill)")
            if let hints = d.hints { #expect(shown.map(\.hint) == hints, "\(d.drill)") }
        }
    }
}
