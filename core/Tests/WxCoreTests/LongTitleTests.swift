import Testing
@testable import WxCore

/// A title that's too long ends at the last word that fits, and the rest goes at the top of the
/// to-do's page. The same cases as the server (fixtures/long_titles.json).
@Suite struct LongTitleTests {
    struct Case: Decodable { let name: String; let title: String; let fit: String; let rest: String? }
    struct Cases: Decodable { let max: Int; let cases: [Case] }

    @Test func everyCase() throws {
        let fixture = try Fixtures.load("long_titles.json", as: Cases.self)
        for c in fixture.cases {
            let got = TaskRecord.split(c.title, max: fixture.max)
            #expect(got.title == c.fit && got.rest == c.rest, "\(c.name): \(got)")
        }
    }

    /// 40 words of 6 letters and a space: 280 characters.
    let long = (1...40).map { String(format: "word%02d", $0) }.joined(separator: " ")

    func engine() async throws -> SyncEngine {
        let store = try Store()
        try store.setMeta("user_id", "me")
        return try SyncEngine(store: store, transport: NoServer(), userID: "me")
    }

    @Test func aNewToDoKeepsTheRestOnItsPage() async throws {
        let e = try await engine()
        let list = try await e.createList(title: "Trip")
        let task = try await e.createTask(listID: list.id, title: long)
        #expect(task.title.count <= TaskRecord.maxTitle && task.title.hasSuffix("word36"))
        #expect(try e.store.page(forTask: task.id)?.plainText == "word37 word38 word39 word40")
    }

    @Test func renamingPutsTheRestAboveWhatThePageHad() async throws {
        let e = try await engine()
        let list = try await e.createList(title: "Trip")
        let task = try await e.createTask(listID: list.id, title: "Short")
        try await e.writeAtEndOfPage(taskID: task.id, text: "Notes from before")
        try await e.updateTask(task.id) { [long] in $0.title = long }
        #expect(try e.store.tasks(inList: list.id).first?.title.hasSuffix("word36") == true)
        #expect(try e.store.page(forTask: task.id)?.plainText == "word37 word38 word39 word40\nNotes from before")
    }

    @Test func aTitleThatFitsMakesNoPage() async throws {
        let e = try await engine()
        let list = try await e.createList(title: "Trip")
        let task = try await e.createTask(listID: list.id, title: "Buy milk")
        try await e.updateTask(task.id) { $0.title = "Buy oat milk" }
        #expect(try e.store.page(forTask: task.id) == nil)
    }
}
