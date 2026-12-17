import Foundation
import Testing
@testable import WxCore

@Suite("Reminders at a place")
struct PlaceRemindersTests {
    func setup() async throws -> (SyncEngine, Store, ListRecord) {
        let store = try Store()
        try store.setMeta("user_id", "me")
        let engine = try SyncEngine(store: store, transport: NoServer(), userID: "me")
        return (engine, store, try await engine.createList(title: "Einkauf"))
    }

    @Test func theServersPlaceHasNoTimeAndIsKeptAsOne() throws {
        let json = """
        {"id":"r1","revision":3,"user_id":"u","task_id":"t","remind_at":null,"mode":"place","day_offset":null,"local_time":null,
         "time_zone":null,"latitude":47.3769,"longitude":8.5417,"radius":150,"place_name":"Migros","place_trigger":"arrive"}
        """
        let r = try JSONDecoder().decode(ReminderRecord.self, from: Data(json.utf8))
        #expect(r.isPlace && r.remindAt == "" && r.radius == 150 && r.placeName == "Migros" && r.placeTrigger == "arrive")
        // Sent back: a place with its fields, a time reminder with the place fields null.
        let sent = try r.json()
        #expect(sent["radius"]?.intValue == 150)
        let timed = ReminderRecord(id: "r2", revision: 1, userID: "u", taskID: "t", remindAt: "2026-12-20T08:00:00Z")
        #expect(try timed.json()["latitude"] == .null)
    }

    @Test func aPlaceNeverCountsAsTheTimeReminder() async throws {
        let (engine, store, list) = try await setup()
        let task = try await engine.createTask(listID: list.id, title: "Milch")
        try await engine.setPlaceReminder(task: task.id, latitude: 47.37, longitude: 8.54, radius: 150, name: " Migros ", trigger: .arrive)
        #expect(try store.reminder(forTask: task.id) == nil)
        #expect(try store.placeReminder(forTask: task.id)?.placeName == "Migros")
        try await engine.setReminder(task: task.id, at: "2030-01-01T08:00:00Z")
        #expect(try store.reminder(forTask: task.id)?.mode == "fixed")
        // Clearing the time leaves the place, and the other way round.
        try await engine.clearReminder(task: task.id)
        #expect(try store.placeReminder(forTask: task.id) != nil)
        try await engine.clearPlaceReminder(task: task.id)
        #expect(try store.placeReminder(forTask: task.id) == nil)
    }

    @Test func movingAPlaceKeepsOneAndTheServersLimitsHold() async throws {
        let (engine, store, list) = try await setup()
        let task = try await engine.createTask(listID: list.id, title: "Paket")
        try await engine.setPlaceReminder(task: task.id, latitude: 1, longitude: 2, radius: 100, name: nil, trigger: .arrive)
        try await engine.setPlaceReminder(task: task.id, latitude: 3, longitude: 4, radius: 300, name: "Post", trigger: .leave)
        let all = try store.fetchAll(ReminderRecord.self).filter(\.isPlace)
        #expect(all.count == 1 && all[0].radius == 300 && all[0].placeTrigger == "leave")
        for bad in [(91.0, 0.0, 100), (0.0, 181.0, 100), (0.0, 0.0, 10), (0.0, 0.0, 6000)] {
            await #expect(throws: SyncEngine.EngineError.self) {
                try await engine.setPlaceReminder(task: task.id, latitude: bad.0, longitude: bad.1, radius: bad.2, name: nil, trigger: .arrive)
            }
        }
        let watched = try store.watchedPlaces()
        #expect(watched.count == 1 && watched[0].title == "Paket" && watched[0].trigger == .leave)
        try await engine.completeTask(task.id)
        #expect(try store.watchedPlaces().isEmpty)
    }
}
