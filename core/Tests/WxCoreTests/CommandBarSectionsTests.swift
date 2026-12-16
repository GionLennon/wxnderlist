import Foundation
import Testing
@testable import WxCore

@Suite struct CommandBarSectionsTests {
    let inbox = ListRecord(id: "l0", revision: 1, title: "Inbox", isInbox: true)
    let groceries = ListRecord(id: "l1", revision: 1, title: "Groceries")
    let garden = ListRecord(id: "l2", revision: 1, title: "Garden")
    let milk = TaskRecord(id: "t1", revision: 1, listID: "l1", title: "Milk", position: "a0")

    func context(_ task: TaskRecord?, here: String? = "list:l1", recentLists: [String] = []) -> CommandBar.Context {
        CommandBar.Context(selected: task, lists: [inbox, groceries, garden], themes: ["Mint", "Nord"], soundOn: true, here: here, recentLists: recentLists)
    }

    func sections(_ q: String, _ c: CommandBar.Context, hits: [CommandSearch.Hit] = [], recent: [CommandSearch.Result] = []) -> [CommandBarSections.Section] {
        let lists = c.lists.map { (id: $0.id, title: CommandBar.name($0)) }
        let results = CommandSearch.results(q, commands: CommandBar.commands(c), defaults: CommandBar.defaults(c), lists: lists, hits: hits)
        return CommandBarSections.sections(query: q, results: results, recent: recent, context: c)
    }

    func titles(_ sections: [CommandBarSections.Section]) -> [String] { sections.map(\.title) }
    func ids(_ section: CommandBarSections.Section) -> [String] { section.results.map(\.id) }

    @Test func nothingTypedIsTheItemsCommandsThenAddToThenGoTo() {
        let c = context(milk, recentLists: ["l2"])
        let s = sections("", c)
        #expect(titles(s) == ["Milk", "Add to Groceries", "Go to"])
        #expect(ids(s[2]) == ["command:go:inbox", "command:go:today", "list:l2"])
        #expect(titles(sections("", context(nil, here: "smart:today"))) == ["Add to Inbox", "Go to"])
    }

    @Test func recentComesFirstAndIsntRepeated() {
        let c = context(milk)
        let all = CommandBar.commands(c)
        let recent = CommandBarSections.recent(["command:theme:Nord", "command:move:gone", "command:star", "list:l2", "item:t9", "command:help"],
                                               commands: all, lists: c.lists,
                                               item: { $0 == "t9" ? .item(taskID: "t9", title: "Hose", listTitle: "Garden", matched: "task", snippet: "") : nil })
        // A command no longer offered is skipped; three at most.
        #expect(recent.map(\.id) == ["command:theme:Nord", "command:star", "list:l2"])
        let s = sections("", c, recent: recent)
        #expect(titles(s).first == "Recent")
        #expect(!ids(s[1]).contains("command:star"))
    }

    @Test func recentOnlyWhenNothingIsTyped() {
        let s = sections("due", context(milk), recent: [.command(Command("star", "Star", "★"))])
        #expect(!titles(s).contains("Recent"))
    }

    @Test func typedResultsGoUnderTheirSectionsThenTheQuickAddRow() {
        var page = milk
        page.kind = .page
        let hits = [CommandSearch.Hit(taskID: "t9", title: "Garden hose", listTitle: "Garden", matched: "task", snippet: "")]
        let s = sections("gar", context(page), hits: hits)
        #expect(titles(s) == ["Move to", "Lists", "Items", ""])
        #expect(ids(s[2]) == ["item:t9", "all:gar"])
        #expect(ids(s[3]) == ["add:gar"])
        #expect(titles(sections("theme", context(page))) == ["Themes", ""])
    }

    @Test func theSelectionsSectionIsNamedForItOrItsKind() {
        let star = CommandSearch.Result.command(Command("star", "Star", "★"))
        #expect(CommandBarSections.section(of: star, context: context(milk), typed: false) == "Milk")
        var untitled = milk
        untitled.title = " "
        untitled.kind = .link
        #expect(CommandBarSections.section(of: star, context: context(untitled), typed: false) == "Link")
    }

    @Test func rememberingMovesItToTheFront() {
        #expect(CommandBarSections.remember("b", in: ["a", "b", "c"]) == ["b", "a", "c"])
        #expect(CommandBarSections.remember("z", in: ["a", "b", "c"], keep: 3) == ["z", "a", "b"])
    }

    @Test func shortcutsSplitIntoKeys() {
        #expect(CommandBarSections.keys("⌘↩") == ["⌘", "↩"])
        #expect(CommandBarSections.keys("⌃⌥⌘N") == ["⌃", "⌥", "⌘", "N"])
        #expect(CommandBarSections.keys("Space") == ["Space"])
        #expect(CommandBarSections.keys("⌘") == ["⌘"])
        #expect(CommandBarSections.keys("") == [])
    }
}
