import Foundation
import Testing
@testable import WxCore

/// Subtasks against a running dev server (WX_SERVER_URL), like IntegrationTests.
@Suite(.enabled(if: serverURL != nil), .serialized)
struct SubtaskIntegrationTests {
    @Test func subtasksSyncAndStayInOrder() async throws {
        let phone = try await Device.signIn("ann")
        let list = try await phone.engine.createList(title: "Kitchen")
        let task = try await phone.engine.createTask(listID: list.id, title: "Tile the floor")
        let grout = try await phone.engine.addSubtask(to: task.id, title: "Pick grout")
        let spacers = try await phone.engine.addSubtask(to: task.id, title: "Buy spacers")
        try await phone.engine.reorderSubtask(spacers.id, .before(grout.id))
        try await phone.engine.sync()
        #expect(try phone.store.allPending().isEmpty)

        let laptop = try await phone.anotherDevice(email: try phone.email())
        try await laptop.engine.sync()
        #expect(try laptop.store.subtasks(forTask: task.id).map(\.title) == ["Buy spacers", "Pick grout"])

        // Ticked on the laptop, seen on the phone; the to-do's row counts it.
        try await laptop.engine.setSubtask(grout.id, completed: true)
        try await laptop.engine.sync()
        try await phone.engine.sync()
        let progress = try phone.store.subtaskProgress(forTask: task.id)
        #expect(progress.done == 1 && progress.total == 2)

        // Completing the to-do leaves its subtasks as they are.
        try await phone.engine.completeTask(task.id)
        try await phone.engine.sync()
        #expect(try phone.store.subtasks(forTask: task.id).map(\.completed) == [false, true])

        // Deleted on one device, gone on the other.
        try await phone.engine.deleteSubtask(spacers.id)
        try await phone.engine.sync()
        try await laptop.engine.sync()
        #expect(try laptop.store.subtasks(forTask: task.id).map(\.title) == ["Pick grout"])
    }

    @Test func editsToDifferentFieldsOfOneSubtaskBothSurvive() async throws {
        let phone = try await Device.signIn("ann")
        let list = try await phone.engine.createList(title: "Kitchen")
        let task = try await phone.engine.createTask(listID: list.id, title: "Tile the floor")
        let grout = try await phone.engine.addSubtask(to: task.id, title: "Pick grout")
        try await phone.engine.sync()
        let laptop = try await phone.anotherDevice(email: try phone.email())
        try await laptop.engine.sync()

        try await phone.engine.renameSubtask(grout.id, title: "Pick grey grout")
        try await laptop.engine.setSubtask(grout.id, completed: true)
        try await phone.engine.sync()
        try await laptop.engine.sync()  // stale: 409, three-way merge, retry
        try await phone.engine.sync()
        for device in [phone, laptop] {
            let s = try #require(try device.store.fetch(SubtaskRecord.self, id: grout.id))
            #expect(s.title == "Pick grey grout" && s.completed)
        }
    }

    @Test func tabNestsAToDoAndShiftTabPromotesItBack() async throws {
        let phone = try await Device.signIn("ann")
        // In the order they're added (new to-dos go to the top by default).
        try await phone.engine.setSetting("new_todo_position", "bottom")
        let list = try await phone.engine.createList(title: "Kitchen")
        let parent = try await phone.engine.createTask(listID: list.id, title: "Tile the floor")
        let child = try await phone.engine.createTask(listID: list.id, title: "Buy spacers")
        let below = try await phone.engine.createTask(listID: list.id, title: "Paint")

        let subtask = try await phone.engine.nestTask(child.id, under: parent.id)
        #expect(try phone.store.tasks(inList: list.id).map(\.title) == ["Tile the floor", "Paint"])
        #expect(try phone.store.subtasks(forTask: parent.id).map(\.title) == ["Buy spacers"])
        // On the parent's page, where a subtask typed there would be.
        #expect(try phone.store.page(forTask: parent.id)?.blocks.compactMap(\.ref) == [subtask.id])
        // One level deep: a to-do with subtasks can't be nested.
        await #expect(throws: SyncEngine.EngineError.self) { try await phone.engine.nestTask(parent.id, under: below.id) }

        let promoted = try await phone.engine.promoteSubtask(subtask.id)
        #expect(try phone.store.sortedTasks(inList: list.id).map(\.title) == ["Tile the floor", "Buy spacers", "Paint"])
        #expect(promoted.title == "Buy spacers")
        try await phone.engine.sync()
        #expect(try phone.store.allPending().isEmpty)
        #expect(try phone.store.subtasks(forTask: parent.id).isEmpty)
    }
}
