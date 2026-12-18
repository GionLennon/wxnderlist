import Foundation

/// To-dos the person just ticked, shown done for a moment before the write
/// (so the tick is seen before the row slides away). This is the only state a
/// to-do row has besides the stored to-do itself: rows are drawn from
/// `TaskRowState(task:pending:)` and keep nothing of their own.
///
/// Entries expire on their own after `lifetime`, so a write that never
/// finishes (or a missed `end`) can't leave a row looking done.
public struct PendingCompletions: Equatable, Sendable {
    /// Longer than the pause before the write; only a safety net.
    public static let lifetime: TimeInterval = 3

    struct Entry: Equatable, Sendable {
        var token: Int
        var started: Date
    }

    private var entries: [String: Entry] = [:]
    private var nextToken = 0

    public init() {}

    /// Whether `id` is ticked and not yet written.
    public func contains(_ id: String, at now: Date = Date()) -> Bool {
        guard let entry = entries[id] else { return false }
        return now.timeIntervalSince(entry.started) < Self.lifetime
    }

    /// Starts showing `id` as done. The token identifies this tick: the delayed
    /// write goes ahead only if `isCurrent` still holds (not cancelled, not re-ticked).
    @discardableResult
    public mutating func begin(_ id: String, at now: Date = Date()) -> Int {
        nextToken += 1
        entries[id] = Entry(token: nextToken, started: now)
        return nextToken
    }

    public func isCurrent(_ id: String, token: Int, at now: Date = Date()) -> Bool {
        entries[id]?.token == token && contains(id, at: now)
    }

    /// Stops showing `id` as pending: the write landed, failed, or was cancelled.
    public mutating func end(_ id: String) {
        entries[id] = nil
    }

    public var isEmpty: Bool { entries.isEmpty }
}

/// What tapping a to-do's checkbox does, given what's stored and what's pending.
public enum CompletionTap: Equatable, Sendable {
    /// Open and not ticked: tick it, write after a pause.
    case complete
    /// Ticked a moment ago, not written yet: untick, write nothing.
    case cancel
    /// Completed: reopen it now.
    case reopen
    /// A page, link or file: only to-dos complete.
    case notATodo

    public init(task: TaskRecord, pending: PendingCompletions, now: Date = Date()) {
        if task.kind != .todo { self = .notATodo }
        else if task.completed { self = .reopen }
        else if pending.contains(task.id, at: now) { self = .cancel }
        else { self = .complete }
    }
}

/// How a to-do's row looks, as a function of the stored to-do and the pending
/// ticks, and nothing else. Both apps draw rows from this.
public struct TaskRowState: Equatable, Sendable {
    /// The checkbox is ticked.
    public let checked: Bool
    /// Ticked but not written yet (drawn in the accent color, details faded).
    public let completing: Bool
    /// The title is struck through and secondary.
    public let struck: Bool
    /// Due date and hashtag highlighting show only for open to-dos.
    public let showsDue: Bool
    /// What a tap on the checkbox does.
    public let tap: CompletionTap

    public init(task: TaskRecord, pending: PendingCompletions, now: Date = Date()) {
        // A completed to-do is never "completing": the store already says done.
        let completing = !task.completed && pending.contains(task.id, at: now)
        checked = task.completed || completing
        self.completing = completing
        struck = checked
        showsDue = !checked
        tap = CompletionTap(task: task, pending: pending, now: now)
    }

    /// "Turn into page" is offered: an open to-do. A page can't be completed, so a completed
    /// to-do (or one just ticked) is reopened first.
    public var canTurnIntoPage: Bool { tap == .complete }

    /// VoiceOver label and tooltip for the checkbox.
    public var actionTitle: String {
        switch tap {
        case .complete: String(localized: "Complete")
        case .cancel: String(localized: "Undo Complete")
        case .reopen: String(localized: "Reopen")
        case .notATodo: ""
        }
    }
}
