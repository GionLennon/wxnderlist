import Foundation
import Testing
@testable import WxCore

@Suite struct TaskMarkdownTests {
    @Test func openAndCompletedWithSubtasksIndented() {
        let text = TaskMarkdown.text([
            .init(title: "Milk", completed: false, subtasks: [.init(title: "Oat", completed: true), .init(title: "Whole", completed: false)]),
            .init(title: "Call mom #family", completed: true),
        ])
        #expect(text == "- [ ] Milk\n  - [x] Oat\n  - [ ] Whole\n- [x] Call mom #family")
    }

    @Test func pastedLinesLoseTheirListMarks() {
        #expect(TaskMarkdown.title(fromLine: "- [ ] Milk") == "Milk")
        #expect(TaskMarkdown.title(fromLine: "  - [x] Oat") == "Oat")
        #expect(TaskMarkdown.title(fromLine: "* Eggs") == "Eggs")
        #expect(TaskMarkdown.title(fromLine: "☑ Bread") == "Bread")
        #expect(TaskMarkdown.title(fromLine: "[X] Jam") == "Jam")
        #expect(TaskMarkdown.title(fromLine: "Plain words") == "Plain words")
        // A dash inside a title stays; a blank line is nothing.
        #expect(TaskMarkdown.title(fromLine: "Re-pot the fern") == "Re-pot the fern")
        #expect(TaskMarkdown.title(fromLine: "   ") == nil)
        #expect(TaskMarkdown.title(fromLine: "- ") == nil)
    }

    @Test func copiedTextPastesBackAsTheSameTitles() {
        let items: [TaskMarkdown.Item] = [.init(title: "Milk", completed: false), .init(title: "Eggs", completed: true)]
        let lines = TaskMarkdown.text(items).split(separator: "\n").compactMap { TaskMarkdown.title(fromLine: String($0)) }
        #expect(lines == ["Milk", "Eggs"])
    }

    @Test func storeCopiesTasksWithTheirSubtasks() async throws {
        let store = try Store()
        let engine = try SyncEngine(store: store, transport: NoServer(), userID: "me")
        let list = try await engine.createList(title: "Shop")
        let milk = try await engine.createTask(listID: list.id, title: "Milk")
        let eggs = try await engine.createTask(listID: list.id, title: "Eggs")
        _ = try await engine.addSubtask(to: milk.id, title: "Oat")
        #expect(try store.markdown(forTasks: [milk, eggs]) == "- [ ] Milk\n  - [ ] Oat\n- [ ] Eggs")
    }
}
