import Foundation
import GRDB
import Testing
@testable import WxCore

@Suite struct RowDetailTests {
    @Test func eachKindsSecondText() throws {
        let store = try Store()
        try store.write { db in
            try ListRecord(id: "l1", revision: 1, title: "Kitchen").insert(db)
            var link = TaskRecord(id: "link", revision: 1, listID: "l1", title: "Grout colour guide", position: "a0")
            link.kind = .link; link.url = "https://www.shop.example/grout"
            try link.insert(db)
            var file = TaskRecord(id: "file", revision: 1, listID: "l1", title: "Floor plan.pdf", position: "a1")
            file.kind = .file
            try file.insert(db)
            try FileRecord(id: "f1", revision: 1, taskID: "file", listID: "l1", uploaderID: "me", name: "Floor plan.pdf",
                           contentType: "application/pdf", byteSize: 2_400_000, state: "uploaded").insert(db)
            var note = TaskRecord(id: "note", revision: 1, listID: "l1", title: "Measurements", position: "a2")
            note.kind = .page
            try note.insert(db)
            // A note's text is its page; an old note row isn't read.
            try NoteRecord(id: "n1", revision: 1, taskID: "note", listID: "l1", body: Data(), plainText: "An old note",
                           checklist: [], checklistTotal: 0, checklistDone: 0, createdByID: nil).insert(db)
            try PageRecord(id: "p1", revision: 1, taskID: "note", listID: "l1", body: Data(), plainText: "Measurements\nWall 3.40 m\n\nwindow 1.20 m", createdByID: nil).insert(db)
            try TaskRecord(id: "todo", revision: 1, listID: "l1", title: "Call", position: "a3").insert(db)
        }
        func detail(_ id: String) throws -> String? { TaskRowContent.detail(try #require(try store.fetch(TaskRecord.self, id: id)), store: store) }
        #expect(try detail("link") == "shop.example")
        // The size as the system writes it in this locale ("2.4 MB", "2,4 MB").
        #expect(try detail("file")?.hasPrefix("PDF · " + ByteCountFormatter.string(fromByteCount: 2_400_000, countStyle: .file)) == true)
        #expect(try detail("note") == "Wall 3.40 m · window 1.20 m")
        #expect(try detail("todo") == nil)
        // A page item's row also carries its mark, from the same text; other kinds have none.
        func row(_ id: String) throws -> TaskRowContent {
            TaskRowContent.make(try #require(try store.fetch(TaskRecord.self, id: id)), store: store, pending: PendingCompletions(), showList: false)
        }
        #expect(try row("note").pageMark == PagePreview.lines("Measurements\nWall 3.40 m\n\nwindow 1.20 m", title: "Measurements"))
        #expect(try row("note").pageMark?[1] == PagePreview.Bar(0, 8))
        #expect(try row("todo").pageMark == nil)
    }

    @Test func aLongPagesRowReadsOnlyItsStart() throws {
        let store = try Store()
        let long = "First line\n" + String(repeating: "word ", count: 10_000)
        try store.write { db in
            try ListRecord(id: "l1", revision: 1, title: "Notes").insert(db)
            var page = TaskRecord(id: "page", revision: 1, listID: "l1", title: "Long", position: "a0")
            page.kind = .page
            try page.insert(db)
            try PageRecord(id: "p1", revision: 1, taskID: "page", listID: "l1", body: Data(), plainText: long, createdByID: nil).insert(db)
        }
        #expect(try store.pageText(forTask: "page")?.count == Store.rowPageText)
        let row = TaskRowContent.make(try #require(try store.fetch(TaskRecord.self, id: "page")), store: store, pending: PendingCompletions(), showList: false)
        // As full as the whole page would make it, and the second text starts as it would.
        #expect(row.pageMark == PagePreview.lines(long, title: "Long"))
        #expect(row.detail?.hasPrefix("First line · word word") == true)
    }
}

@Suite struct DueSummaryTests {
    @Test func dateTimeAndRepeat() throws {
        let today = "2026-11-30"
        var c = Calendar(identifier: .gregorian); c.timeZone = .current
        let thursday9 = c.date(from: DateComponents(year: 2026, month: 12, day: 3, hour: 9))!
        #expect(DueLabel.summary(due: nil, reminder: nil, repeats: false, today: today) == nil)
        #expect(DueLabel.summary(due: "2026-12-03", reminder: nil, repeats: false, today: today) == "Thursday")
        let withTime = DueLabel.summary(due: "2026-12-03", reminder: thursday9, repeats: true, today: today) ?? ""
        #expect(withTime.hasPrefix("Thursday ") && withTime.hasSuffix(" ↻") && withTime.contains("9"))
        #expect(DueLabel.summary(due: "2026-12-01", reminder: nil, repeats: false, today: today) == "Tomorrow")
        // A reminder the day before reads apart from the due day.
        let before = DueLabel.summary(due: "2026-12-03", reminder: c.date(byAdding: .day, value: -1, to: thursday9), repeats: false, today: today) ?? ""
        #expect(before.hasPrefix("Thursday · Wednesday "))
    }
}
