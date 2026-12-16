import Foundation
import Testing
@testable import WxCore

/// Row and comment content are values computed from state, compared to decide
/// redraws: everything a row shows must be in its value.
struct RowContentTests {
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    func store() throws -> Store {
        let store = try Store(path: nil)
        try store.write { db in
            try ListRecord(id: "l1", revision: 1, title: "Groceries", position: "a0").insert(db)
            try TaskRecord(id: "t1", revision: 1, listID: "l1", title: "Milk", position: "a0").insert(db)
        }
        return store
    }

    func row(_ store: Store, showList: Bool = false, now: Date? = nil) throws -> TaskRowContent {
        let task = try #require(try store.fetch(TaskRecord.self, id: "t1"))
        return TaskRowContent.make(task, store: store, pending: PendingCompletions(), showList: showList, now: now ?? self.now)
    }

    /// A comment doesn't change the to-do, so a row compared by its to-do
    /// alone would never show the new 💬 count.
    @Test func aCommentChangesTheRowsContentButNotTheToDo() throws {
        let store = try store()
        let before = try row(store)
        try store.write { db in
            try CommentRecord(id: UUIDv7.generate(), revision: 1, taskID: "t1", listID: "l1", authorID: "u1", text: "hi", editedAt: nil).insert(db)
        }
        let after = try row(store)
        #expect(before.task == after.task)
        #expect(before != after)
        #expect(after.comments == 1)
    }

    @Test func subtaskProgressIsInTheContentAndNoteChecklistsAreNot() throws {
        let store = try store()
        let before = try row(store)
        // A note checklist is Markdown, not subtasks: the chip doesn't count it.
        try store.write { db in
            try NoteRecord(id: "n1", revision: 1, taskID: "t1", listID: "l1", body: Data(), plainText: "- [ ] oat\n- [x] whole", checklist: [.init(text: "oat", checked: false), .init(text: "whole", checked: true)], checklistTotal: 2, checklistDone: 1, createdByID: nil).insert(db)
        }
        #expect(try row(store).subtasksTotal == 0)
        try store.write { db in
            try SubtaskRecord(id: "s1", revision: 1, taskID: "t1", listID: "l1", title: "oat", completed: false, position: "a0", createdByID: nil).insert(db)
            try SubtaskRecord(id: "s2", revision: 1, taskID: "t1", listID: "l1", title: "whole", completed: true, position: "a1", createdByID: nil).insert(db)
        }
        let after = try row(store)
        #expect(before != after)
        #expect(after.subtasksDone == 1 && after.subtasksTotal == 2)
    }

    @Test func aListRenameChangesRowsThatShowTheListName() throws {
        let store = try store()
        let before = try row(store, showList: true)
        try store.write { db in
            var l = try #require(try ListRecord.fetchOne(db, key: "l1"))
            l.title = "Food"
            try l.update(db)
        }
        let after = try row(store, showList: true)
        #expect(before.listName == "Groceries" && after.listName == "Food")
        #expect(before != after)
    }

    /// A due label depends on the day it's shown, so the content does too.
    @Test func theDayIsInTheContent() throws {
        let store = try store()
        let today = Store.localDate(now), tomorrow = Store.localDate(now, addingDays: 1)
        try store.write { db in
            var t = try #require(try TaskRecord.fetchOne(db, key: "t1"))
            t.dueDate = tomorrow
            try t.update(db)
        }
        let todayRow = try row(store)
        let tomorrowRow = try row(store, now: now.addingTimeInterval(86_400))
        #expect(todayRow.due?.label == "Tomorrow" && todayRow.due?.tone == .later)
        #expect(tomorrowRow.due?.label == "Today" && tomorrowRow.due?.tone == .today)
        #expect(todayRow != tomorrowRow)
        #expect(DueLabel.tone(today, today: tomorrow) == .overdue)
        #expect(DueLabel.short(today, today: tomorrow) == "Yesterday")
    }

    @Test func completedToDosShowNoDue() throws {
        let store = try store()
        try store.write { db in
            var t = try #require(try TaskRecord.fetchOne(db, key: "t1"))
            t.dueDate = Store.localDate(now)
            t.completed = true
            try t.update(db)
        }
        #expect(try row(store).due == nil)
    }

    @Test func relativeTimesAreNeverInTheFuture() {
        #expect(RelativeTime.text(now.addingTimeInterval(5), now: now) == "just now")
        #expect(RelativeTime.text(now.addingTimeInterval(-0.4), now: now) == "just now")
        #expect(RelativeTime.text(now.addingTimeInterval(-59), now: now) == "just now")
        let later = RelativeTime.text(now.addingTimeInterval(-125), now: now)
        #expect(later.contains("2 minutes") && later.contains("ago"))
        // Stable within a minute: the text only changes when a minute passes.
        #expect(RelativeTime.text(now.addingTimeInterval(-121), now: now) == RelativeTime.text(now.addingTimeInterval(-179), now: now))
    }

    @Test func stableHashesAreTheSameEveryTime() {
        #expect(StableHash.hue("Ann") == StableHash.hue("Ann"))
        #expect(StableHash.hue("Ann") != StableHash.hue("Bob"))
        // A fixed value: the same on every launch (hashValue isn't).
        #expect(StableHash.fnv1a("") == 0xcbf2_9ce4_8422_2325)
    }

    /// Today and Tomorrow say where each to-do is from (its list), not the day the
    /// smart list is already about: a row there repeated "Today" on every line.
    func smartRow(_ store: Store, due: String?, repeats: Bool = false, smart: Store.SmartList?) throws -> TaskRowContent {
        try store.write { db in
            var t = try #require(try TaskRecord.fetchOne(db, key: "t1"))
            t.dueDate = due
            t.recurrenceType = repeats ? "day" : nil
            try t.update(db)
        }
        let task = try #require(try store.fetch(TaskRecord.self, id: "t1"))
        return TaskRowContent.make(task, store: store, pending: PendingCompletions(), showList: smart != nil, smart: smart, now: now)
    }

    @Test func smartListsShowTheListNotTheirOwnDay() throws {
        let store = try store()
        let today = Store.localDate(now), tomorrow = Store.localDate(now, addingDays: 1), yesterday = Store.localDate(now, addingDays: -1)
        let inToday = try smartRow(store, due: today, smart: .today)
        #expect(inToday.listName == "Groceries")
        #expect(inToday.due == nil && inToday.dueText == nil)
        // Overdue is still said (Today holds it, but it wasn't due today).
        let overdue = try smartRow(store, due: yesterday, smart: .today)
        #expect(overdue.due?.label == "Yesterday" && overdue.due?.tone == .overdue && overdue.dueText == "Yesterday")
        // A repeating one keeps its repeat icon alone.
        let repeatsToday = try smartRow(store, due: today, repeats: true, smart: .today)
        #expect(repeatsToday.dueText == nil && repeatsToday.dateMarks == [.repeats] && repeatsToday.showsDate)
        // Tomorrow leaves out tomorrow.
        let inTomorrow = try smartRow(store, due: tomorrow, smart: .tomorrow)
        #expect(inTomorrow.due == nil && inTomorrow.listName == "Groceries")
        // Elsewhere the day is said, as before.
        #expect(try smartRow(store, due: today, smart: nil).dueText == "Today")
        let repeating = try smartRow(store, due: today, repeats: true, smart: nil)
        #expect(repeating.dueText == "Today" && repeating.dateMarks == [.repeats])
        #expect(try smartRow(store, due: today, smart: .starred).dueText == "Today")
        #expect(try smartRow(store, due: nil, repeats: true, smart: .today).showsDate == false)
    }

    /// A set reminder shows a bell right of the due date, a repeat a
    /// repeat icon after it. Only my own reminder counts; done to-dos show neither.
    @Test func remindersAndRepeatsShowIconsAfterTheDate() throws {
        let store = try store()
        try store.setMeta("user_id", "me")
        let tomorrow = Store.localDate(now, addingDays: 1)
        #expect(try smartRow(store, due: tomorrow, smart: nil).dateMarks == [])
        try store.write { db in
            try ReminderRecord(id: "r0", revision: 1, userID: "someone", taskID: "t1", remindAt: "2027-01-01T08:00:00Z").insert(db)
        }
        #expect(try smartRow(store, due: tomorrow, smart: nil).dateMarks == [], "someone else's reminder")
        try store.write { db in
            try ReminderRecord(id: "r1", revision: 1, userID: "me", taskID: "t1", remindAt: "2027-01-01T08:00:00Z").insert(db)
        }
        let both = try smartRow(store, due: tomorrow, repeats: true, smart: nil)
        #expect(both.dueText == "Tomorrow" && both.dateMarks == [.reminder, .repeats])
        #expect(both.dateDescription == "Tomorrow, reminder, repeats")
        #expect(RowIndicator.shown(both, here: false) == [.date])
        // A reminder without a due date still shows its bell in the date's place.
        let undated = try smartRow(store, due: nil, smart: nil)
        #expect(undated.dueText == nil && undated.dateMarks == [.reminder] && RowIndicator.shown(undated, here: false) == [.date])
        // Done: nothing in the date's place.
        try store.write { db in
            var t = try #require(try TaskRecord.fetchOne(db, key: "t1"))
            t.completed = true
            try t.update(db)
        }
        #expect(try row(store).showsDate == false)
    }

    /// Rows are one line, as on the Mac: a long title ends in "…", open or struck through.
    @Test func titlesTakeOneLineOpenOrStruck() throws {
        let store = try store()
        #expect(try row(store).titleLineLimit == 1)
        try store.write { db in
            var t = try #require(try TaskRecord.fetchOne(db, key: "t1"))
            t.completed = true
            try t.update(db)
        }
        let done = try row(store)
        #expect(done.state.struck)
        #expect(done.titleLineLimit == 1)
    }
}
