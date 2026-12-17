import Foundation
import Testing
@testable import WxCore

/// Adding in a smart list reads what's typed as in a list (MixedAdd): an address makes a link,
/// "/todo" keeps it a to-do. Whatever its kind, it gets what that smart list shows, so it's there.
struct SmartAddTests {
    @Test func aLinkAddedInASmartListIsALinkAndShowsThere() async throws {
        let store = try Store()
        try store.setMeta("user_id", "me")
        let engine = try SyncEngine(store: store, transport: NoServer(), userID: "me")
        let inbox = try await engine.createList(title: "Inbox")
        let now = Date()
        let today = Store.localDate(now)

        let link = try await engine.addItem("https://example.com/tile", toList: inbox.id, now: now, smart: .today)
        #expect(link.kind == .link && link.url == "https://example.com/tile" && link.dueDate == today)
        let todo = try await engine.addItem("/todo https://example.com/tile", toList: inbox.id, now: now, smart: .tomorrow)
        #expect(todo.kind == .todo && todo.title == "https://example.com/tile" && todo.dueDate == Store.dayAfter(today))
        let typed = try await engine.addItem("Call the tiler tomorrow", toList: inbox.id, now: now, smart: .today)
        #expect(typed.dueDate == Store.dayAfter(today))
        let starred = try await engine.addItem("Tiles; grey or white", toList: inbox.id, now: now, smart: .starred)
        #expect(starred.kind == .todo && starred.starred)
        let page = try await engine.addItem("/page Tiles; grey or white", toList: inbox.id, now: now, smart: .assigned)
        #expect(page.kind == .page && page.assigneeID == "me")

        let shown = try store.smartLists([.today, .tomorrow, .starred, .assigned], today: today)
        #expect(shown[.today]?.map(\.id).contains(link.id) == true)
        #expect(shown[.tomorrow]?.map(\.id).contains(todo.id) == true)
        #expect(shown[.starred]?.map(\.id).contains(starred.id) == true)
        #expect(shown[.assigned]?.map(\.id).contains(page.id) == true)
    }
}
