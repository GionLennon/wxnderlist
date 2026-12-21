import Foundation
import Testing
@testable import WxCore

/// Shopping lists on the phone: the switch, a new item's aisle, a name that's already there coming back,
/// and the list grouped by aisle. The server's twin: `shopping_list_test.exs`, `aisles_test.exs`.
struct ShoppingListTests {
    func setup() async throws -> (SyncEngine, Store, ListRecord) {
        let store = try Store()
        try store.setMeta("user_id", "me")
        let engine = try SyncEngine(store: store, transport: NoServer(), userID: "me")
        let list = try await engine.createList(title: "Einkauf")
        return (engine, store, list)
    }

    @Test func aNewItemGetsItsAisleOnlyInAShoppingList() async throws {
        let (engine, store, list) = try await setup()
        let plain = try await engine.createTask(listID: list.id, title: "Milch")
        #expect(plain.aisle == nil)
        try await engine.setShopping(list.id, true)
        #expect(try store.lists().first { $0.id == list.id }?.shopping == true)
        #expect(try await engine.createTask(listID: list.id, title: "Rüebli").aisle == "produce")
        #expect(try await engine.createTask(listID: list.id, title: "Dingsbums").aisle == "other")
    }

    @Test func theAmountGoesBesideTheNameAndAddsUp() async throws {
        let (engine, store, list) = try await setup()
        try await engine.setShopping(list.id, true)
        let butter = try await engine.addItem("250g Butter", toList: list.id)
        #expect(butter.title == "Butter" && butter.amount == "250 g" && butter.aisle == "dairy")
        guard case .added(let more)? = try await engine.reuseInShopping(listID: list.id, title: "Butter", amount: "300 g") else { Issue.record("not added"); return }
        #expect(more.id == butter.id && more.amount == "550 g")
        try await engine.completeTask(butter.id)
        guard case .reopened(let back)? = try await engine.reuseInShopping(listID: list.id, title: "butter") else { Issue.record("not reopened"); return }
        #expect(back.amount == nil)
        try await engine.setShopping(list.id, false)
        #expect(try await engine.addItem("2 Stühle", toList: list.id).title == "2 Stühle")
        _ = store
    }

    @Test func turningTheSwitchOnGivesTheOldItemsAnAisle() async throws {
        let (engine, store, list) = try await setup()
        let milk = try await engine.createTask(listID: list.id, title: "Milch")
        try await engine.setShopping(list.id, true)
        #expect(try store.fetch(TaskRecord.self, id: milk.id)?.aisle == "dairy")
        try await engine.setShopping(list.id, false)
        #expect(try store.lists().first { $0.id == list.id }?.shopping == false)
    }

    @Test func aMovedItemRemembersItsAisleForTheNextTime() async throws {
        let (engine, store, list) = try await setup()
        try await engine.setShopping(list.id, true)
        let jam = try await engine.createTask(listID: list.id, title: "Ajvar")
        #expect(jam.aisle == "pantry")
        try await engine.updateTask(jam.id) { $0.aisle = "produce" }
        try await engine.completeTask(jam.id)
        #expect(try await engine.createTask(listID: list.id, title: " AJVAR. ").aisle == "produce")
        #expect(try store.aisleForNew(inList: list.id, title: "ajvar") == "produce")
    }

    @Test func aTickedNameComesBackAndAnOpenOneIsPointedAt() async throws {
        let (engine, store, list) = try await setup()
        try await engine.setShopping(list.id, true)
        let milk = try await engine.createTask(listID: list.id, title: "Milch")
        #expect(try await engine.reuseInShopping(listID: list.id, title: "milch") == .alreadyOpen(try store.fetch(TaskRecord.self, id: milk.id)!))
        try await engine.completeTask(milk.id)
        #expect(try store.shoppingCatalogue(inList: list.id) == ["Milch"])
        guard case .reopened(let back)? = try await engine.reuseInShopping(listID: list.id, title: "MILCH") else { Issue.record("not reopened"); return }
        #expect(back.id == milk.id && !back.completed)
        #expect(try await engine.reuseInShopping(listID: list.id, title: "Brot") == nil)
        // Not a shopping list: nothing is reused.
        try await engine.setShopping(list.id, false)
        #expect(try await engine.reuseInShopping(listID: list.id, title: "Milch") == nil)
    }

    @Test func theListGroupsByAisleInWalkingOrder() async throws {
        let (engine, store, list) = try await setup()
        try await engine.setShopping(list.id, true)
        for name in ["Zahnpasta", "Milch", "Rüebli", "Brot", "Dingsbums"] { try await engine.createTask(listID: list.id, title: name) }
        #expect(Grouping.applied(nil, smart: nil, shopping: true) == .aisle)
        #expect(Grouping.applied(nil, smart: nil) == .ungrouped)
        let tasks = try store.sortedTasks(inList: list.id)
        let sections = try #require(try store.sections(tasks, by: .aisle))
        #expect(sections.map(\.title) == ["Produce", "Bakery", "Dairy & eggs", "Personal care", "Other"])
        #expect(sections.map { $0.tasks.map(\.title) } == [["Rüebli"], ["Brot"], ["Milch"], ["Zahnpasta"], ["Dingsbums"]])
    }

    @Test func draggingToAnotherAisleChangesTheAisle() async throws {
        let (engine, store, list) = try await setup()
        try await engine.setShopping(list.id, true)
        let milk = try await engine.createTask(listID: list.id, title: "Milch")
        let item = try #require(try store.groupingItems([milk]).first)
        #expect(Grouping.aisle.change(item, from: "aisle:dairy", to: "aisle:drinks", today: "2026-12-17") == .aisle("drinks"))
        #expect(Grouping.aisle.change(item, from: "aisle:dairy", to: "aisle:nonsense", today: "2026-12-17") == nil)
        #expect(Grouping.aisle.change(item, from: "aisle:dairy", to: "aisle:dairy", today: "2026-12-17") == nil)
        try await engine.apply([(milk.id, .aisle("drinks"))])
        #expect(try store.fetch(TaskRecord.self, id: milk.id)?.aisle == "drinks")
    }

    @Test func theServersJSONCarriesTheFieldsAndAnOldServersLacksThem() throws {
        func decode<T: Decodable>(_ type: T.Type, _ json: String) throws -> T { try JSONDecoder().decode(T.self, from: Data(json.utf8)) }
        let list = try decode(ListRecord.self, #"{"id":"l","revision":1,"title":"x","position":"a0","is_inbox":false,"shopping":true}"#)
        #expect(list.shopping)
        let old = try decode(ListRecord.self, #"{"id":"l","revision":1,"title":"x","position":"a0","is_inbox":false}"#)
        #expect(!old.shopping)
        // An unknown switch is sent as null (the server leaves the list alone), never as false.
        #expect(try old.json()["shopping"] == .null)
        let task = try decode(TaskRecord.self, #"{"id":"t","revision":1,"list_id":"l","title":"Milch","position":"a0","starred":false,"completed":false,"aisle":"dairy"}"#)
        #expect(task.aisle == "dairy")
        #expect(try task.json()["aisle"] == .string("dairy"))
    }
}
