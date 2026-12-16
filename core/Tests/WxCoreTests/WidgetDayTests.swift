import Foundation
import Testing
@testable import WxCore

/// The widget shows `snapshot.on(today)`: a function of what the app wrote and
/// the day, so it's right past midnight without the app, and after taps.
struct WidgetDayTests {
    let snapshot = WidgetSnapshot(date: "2026-11-27", items: [
        .init(id: "late", title: "Late", list: "Inbox", overdue: true, starred: false, due: "2026-11-26"),
        .init(id: "today", title: "Today", list: "Inbox", overdue: false, starred: false, due: "2026-11-27"),
        .init(id: "tomorrow", title: "Tomorrow", list: "Inbox", overdue: false, starred: false, due: "2026-11-28"),
    ], count: 2)

    @Test func onTheDayItWasWritten() {
        let today = snapshot.on("2026-11-27")
        #expect(today.items.map(\.id) == ["late", "today"])
        #expect(today.count == 2)
        #expect(today.items.map(\.overdue) == [true, false])
    }

    @Test func pastMidnightWithoutTheApp() {
        let tomorrow = snapshot.on("2026-11-28")
        #expect(tomorrow.items.map(\.id) == ["late", "today", "tomorrow"])
        #expect(tomorrow.count == 3)
        // Yesterday's "today" is overdue now.
        #expect(tomorrow.items.map(\.overdue) == [true, true, false])
    }

    @Test func aDoubleTapCountsOnce() async throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("widget-day-\(UUID().uuidString)")
        snapshot.save(base: base)
        await WidgetActions.complete("today", base: base)
        await WidgetActions.complete("today", base: base)
        let after = try #require(WidgetSnapshot.load(base: base))
        #expect(after.items.map(\.id) == ["late", "tomorrow"])
        #expect(after.count == 1)
        #expect(after.on("2026-11-27").count == 1)
    }

    /// The widget draws in the account's theme, light or dark, and font: the snapshot names them,
    /// and keeps them past midnight.
    @Test func theSnapshotCarriesTheTheme() async throws {
        let engine = try SyncEngine(store: try Store(), transport: NoServer(), userID: "me")
        try await engine.setSetting("theme", "Everforest")
        try await engine.setSetting("appearance", "dark")
        try await engine.setSetting("font", "serif")
        let made = try WidgetSnapshot.make(engine.store)
        #expect(made.theme == "Everforest" && made.appearance == "dark" && made.font == "serif")
        #expect(made.on("2026-11-28").theme == "Everforest" && made.on("2026-11-28").appearance == "dark")
        #expect(made.look.colors(systemDark: false) == Theme.named("Everforest").dark.colors)
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("widget-theme-\(UUID().uuidString)")
        made.save(base: base)
        let loaded = WidgetSnapshot.load(base: base)
        #expect(loaded?.font == "serif" && loaded?.appearance == "dark")
        // A snapshot from before the setting follows the device.
        #expect(WidgetSnapshot(date: "", items: [], count: 0, theme: "Nord").look.mode == .system)
    }

    /// The widget has room for a few: the count is of all of them, today and past midnight, and after a tap.
    @Test(arguments: [59, 60, 61, 130]) func theCountIsOfAllOfThem(_ n: Int) async throws {
        let engine = try SyncEngine(store: try Store(), transport: NoServer(), userID: "me")
        let list = try await engine.createList(title: "Inbox")
        let today = Store.localDate(), tomorrow = Store.localDate(addingDays: 1)
        for i in 1..<n { _ = try await engine.createTask(listID: list.id, title: "Test \(i)", dueDate: today) }
        _ = try await engine.createTask(listID: list.id, title: "Late", dueDate: Store.localDate(addingDays: -3))
        for i in 1...3 { _ = try await engine.createTask(listID: list.id, title: "Tomorrow \(i)", dueDate: tomorrow) }
        let made = try WidgetSnapshot.make(engine.store)
        #expect(made.items.count <= 60)
        #expect(made.count == n && made.on(today).count == n && made.on(tomorrow).count == n + 3)
        #expect(made.list(list.id)?.count == n + 3)

        let base = FileManager.default.temporaryDirectory.appendingPathComponent("widget-count-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: base) }
        made.save(base: base)
        for _ in 0..<2 { _ = await WidgetActions.complete(made.items[0].id, base: base, transport: NoServer()) }
        let after = try #require(WidgetSnapshot.load(base: base))
        #expect(after.on(today).count == n - 1 && after.on(tomorrow).count == n + 2)
    }

    /// A link with a date isn't something to tick; one ticked before it became a link doesn't stop the rest.
    @Test func onlyToDosAreShownAndTicked() async throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("widget-kinds-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: base) }
        let engine = try SyncEngine(store: try Store(), transport: NoServer(), userID: "me")
        let list = try await engine.createList(title: "Inbox")
        for id in ["a", "b", "c"] { _ = try await engine.createTask(listID: list.id, title: id, dueDate: Store.localDate(), id: id) }
        for id in ["a", "b", "gone", "c"] { _ = await WidgetActions.complete(id, base: base, transport: NoServer()) }
        try await engine.updateTask("b") { $0.kind = .link; $0.url = "https://example.org" }
        #expect(Set(try WidgetSnapshot.make(engine.store).items.map(\.id)) == ["a", "c"])
        #expect(try await engine.applyWidgetActions(base: base) == 2)
        let ticked = try engine.store.fetchAll(TaskRecord.self).filter(\.completed).map(\.id)
        #expect(Set(ticked) == ["a", "c"])
        #expect(WidgetActions.queued(base: base).isEmpty)
    }
}
