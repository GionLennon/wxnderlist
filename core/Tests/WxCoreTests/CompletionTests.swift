import Foundation
import Testing
@testable import WxCore

/// A to-do row is a function of the stored to-do and the pending ticks. These
/// pin down that function, including a reopened to-do's box, which is empty again.
struct CompletionTests {
    let t0 = Date(timeIntervalSince1970: 1_000_000)

    func task(_ id: String = "t1", completed: Bool = false) -> TaskRecord {
        TaskRecord(id: id, revision: 1, listID: "l1", title: "Milk", position: "a0", completed: completed)
    }

    @Test func openAndNotTickedIsUnchecked() {
        let state = TaskRowState(task: task(), pending: PendingCompletions(), now: t0)
        #expect(!state.checked && !state.completing && !state.struck && state.showsDue)
        #expect(state.tap == .complete)
    }

    /// Only an open to-do can turn into a page: not a completed one, one just ticked, or another kind.
    @Test func onlyAnOpenToDoCanTurnIntoAPage() {
        var pending = PendingCompletions()
        #expect(TaskRowState(task: task(), pending: pending, now: t0).canTurnIntoPage)
        #expect(!TaskRowState(task: task(completed: true), pending: pending, now: t0).canTurnIntoPage)
        for kind in [TaskRecord.Kind.page, .link, .file] {
            var item = task()
            item.kind = kind
            #expect(!TaskRowState(task: item, pending: pending, now: t0).canTurnIntoPage)
        }
        pending.begin("t1", at: t0)
        #expect(!TaskRowState(task: task(), pending: pending, now: t0.addingTimeInterval(0.2)).canTurnIntoPage)
    }

    @Test func completedIsCheckedAndTapReopens() {
        let state = TaskRowState(task: task(completed: true), pending: PendingCompletions(), now: t0)
        #expect(state.checked && !state.completing && state.struck && !state.showsDue)
        #expect(state.tap == .reopen)
    }

    @Test func tickedNotYetWrittenIsCheckedAndCompleting() {
        var pending = PendingCompletions()
        pending.begin("t1", at: t0)
        let state = TaskRowState(task: task(), pending: pending, now: t0.addingTimeInterval(0.2))
        #expect(state.checked && state.completing && state.struck)
        #expect(state.tap == .cancel)
    }

    /// Step by step: tick, the write lands, reopen. The row
    /// must be unchecked, whatever happened before.
    @Test func reopeningAfterACompletionShowsUnchecked() {
        var pending = PendingCompletions()
        var t = task()
        pending.begin(t.id, at: t0)                       // tapped
        t.completed = true                                // the write landed
        pending.end(t.id)
        #expect(TaskRowState(task: t, pending: pending, now: t0.addingTimeInterval(1)).checked)
        t.completed = false                               // reopened
        let state = TaskRowState(task: t, pending: pending, now: t0.addingTimeInterval(2))
        #expect(!state.checked && !state.struck && !state.completing)
        #expect(state.tap == .complete)
    }

    /// Even if nobody ends the tick (a lost write, a bug), it can't outlive
    /// `lifetime`, so a reopened to-do can't stay checked.
    @Test func aForgottenTickExpires() {
        var pending = PendingCompletions()
        pending.begin("t1", at: t0)
        let reopened = task()   // never completed, tick never ended
        #expect(TaskRowState(task: reopened, pending: pending, now: t0.addingTimeInterval(1)).checked)
        let later = t0.addingTimeInterval(PendingCompletions.lifetime + 0.01)
        #expect(!TaskRowState(task: reopened, pending: pending, now: later).checked)
    }

    /// A completed to-do never shows as "completing", even with a stale tick.
    @Test func storedCompletionWinsOverATick() {
        var pending = PendingCompletions()
        pending.begin("t1", at: t0)
        let state = TaskRowState(task: task(completed: true), pending: pending, now: t0)
        #expect(state.checked && !state.completing && state.tap == .reopen)
    }

    @Test func cancellingATickBeforeTheWriteUnchecksAndStopsTheWrite() {
        var pending = PendingCompletions()
        let token = pending.begin("t1", at: t0)
        #expect(CompletionTap(task: task(), pending: pending, now: t0) == .cancel)
        pending.end("t1")
        #expect(!pending.isCurrent("t1", token: token, at: t0))
        #expect(!TaskRowState(task: task(), pending: pending, now: t0).checked)
    }

    @Test func aReTickMakesTheEarlierWriteStale() {
        var pending = PendingCompletions()
        let first = pending.begin("t1", at: t0)
        pending.end("t1")
        let second = pending.begin("t1", at: t0.addingTimeInterval(0.3))
        #expect(!pending.isCurrent("t1", token: first, at: t0.addingTimeInterval(0.5)))
        #expect(pending.isCurrent("t1", token: second, at: t0.addingTimeInterval(0.5)))
    }

    @Test func ticksAreKeptPerToDo() {
        var pending = PendingCompletions()
        pending.begin("t1", at: t0)
        #expect(TaskRowState(task: task("t1"), pending: pending, now: t0).checked)
        #expect(!TaskRowState(task: task("t2"), pending: pending, now: t0).checked)
    }

    /// The same sequence through a real store: the row state is computed from
    /// what the store holds after each step, the way the apps draw rows.
    @Test func throughTheStoreReopenedIsUnchecked() throws {
        let store = try Store(path: nil)
        try store.write { db in try task().insert(db) }
        func row(_ pending: PendingCompletions, _ now: Date) throws -> TaskRowState {
            let stored = try #require(try store.read { db in try TaskRecord.fetchOne(db, key: "t1") })
            return TaskRowState(task: stored, pending: pending, now: now)
        }
        var pending = PendingCompletions()
        let token = pending.begin("t1", at: t0)
        #expect(try row(pending, t0).checked)
        #expect(pending.isCurrent("t1", token: token, at: t0.addingTimeInterval(0.5)))
        try store.write { db in
            var t = try #require(try TaskRecord.fetchOne(db, key: "t1"))
            t.completed = true
            try t.update(db)
        }
        pending.end("t1")
        #expect(try row(pending, t0.addingTimeInterval(0.6)).checked)
        try store.write { db in
            var t = try #require(try TaskRecord.fetchOne(db, key: "t1"))
            t.completed = false
            try t.update(db)
        }
        let reopened = try row(pending, t0.addingTimeInterval(1))
        #expect(!reopened.checked && !reopened.struck)
    }
}
