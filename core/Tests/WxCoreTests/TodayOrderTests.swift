import Foundation
import Testing
@testable import WxCore

/// Today (and Tomorrow) are ordered by position across lists, so a drag there means
/// something: it sets the to-do's position between its new neighbours, which moves it
/// in its own list too.
struct TodayOrderTests {
    @Test func aDragInTodayMovesItThereAndInItsList() async throws {
        let store = try Store()
        try store.setMeta("user_id", "me")
        let engine = try SyncEngine(store: store, transport: NoServer(), userID: "me")
        let home = try await engine.createList(title: "Home")
        let work = try await engine.createList(title: "Work")
        let today = Store.localDate()
        let dishes = try await engine.createTask(listID: home.id, title: "Dishes", dueDate: today)
        let laundry = try await engine.createTask(listID: home.id, title: "Laundry", dueDate: today)
        let report = try await engine.createTask(listID: work.id, title: "Report", dueDate: today)
        let email = try await engine.createTask(listID: work.id, title: "Email", dueDate: today)
        let later = try await engine.createTask(listID: home.id, title: "Later")
        try await engine.reorderTask(laundry.id, .after(later.id))  // Home: Dishes, Later, Laundry (by position)
        let shown = { try store.smartList(.today).map(\.title) }
        let byPosition = try [dishes, laundry, report, email].map { try store.fetch(TaskRecord.self, id: $0.id)! }
            .sorted { ($0.position, $0.id) < ($1.position, $1.id) }.map(\.title)
        // By position alone, whatever list each is in.
        #expect(try shown() == byPosition)

        // Laundry dragged to the top of Today: first there, and first in Home too.
        try await engine.reorderInSmartList(laundry.id, .today, .top)
        #expect(try shown().first == "Laundry")
        #expect(try store.sortedTasks(inList: home.id).first?.title == "Laundry")

        // Email dragged before Dishes: between Laundry and Dishes in Today.
        try await engine.reorderInSmartList(email.id, .today, .before(dishes.id))
        #expect(try Array(shown().prefix(3)) == ["Laundry", "Email", "Dishes"])
    }
}
