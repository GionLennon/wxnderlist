import Foundation
import GRDB

/// The activity feed and conversations, built on this device from the rows it
/// already has (who created, completed, commented, assigned, joined, invited) — no event log.
/// `ActivityFeed` groups the items into what the popover shows.
extension Store {
    public struct ActivityItem: Sendable, Equatable {
        /// `deleted` and `changed` come only from history (`ActivityFeed.items(history:)`).
        public enum Kind: String, Sendable { case created, completed, commented, mentioned, assigned, joined, invited, deleted, changed }
        public let kind: Kind
        public let actorID: String?
        public let via: String?
        public let at: Date
        public let taskID: String?
        public let listID: String?
        /// The to-do's title (added, completed, assigned), the comment, or the list's (invited).
        public let text: String
        /// Where it happened, by name: the to-do (for comments) and its list.
        public var taskTitle: String?
        public var listTitle: String?
        /// An invitation's membership (a list's or a shared folder's), for Join.
        public var membershipID: String?
        /// Not seen yet: see `activity()` for the one rule.
        public var unread = false
        /// The to-do is completed now (its checkbox in the activity), and how many comments it has.
        public var taskDone = false
        public var taskComments = 0
        /// From history: the entry (for Restore) and, for a change, what changed ("starred").
        public var historyID: String?
        public var detail: String?

        public init(kind: Kind, actorID: String?, at: Date, taskID: String?, listID: String?, text: String,
                    via: String? = nil, taskTitle: String? = nil, listTitle: String? = nil, unread: Bool = false) {
            self.kind = kind
            self.actorID = actorID
            self.via = via
            self.at = at
            self.taskID = taskID
            self.listID = listID
            self.text = text
            self.taskTitle = taskTitle
            self.listTitle = listTitle
            self.unread = unread
        }
        /// Identity for views (rows keyed by item, not position: a new item doesn't shift state onto others).
        public var id: String { historyID ?? "\(kind.rawValue):\(taskID ?? listID ?? ""):\(at.timeIntervalSince1970)" }
    }

    /// Other people's recent actions on lists I can see, newest first.
    ///
    /// Each is unread unless it's been seen, by one rule (docs/features.md, "Activity"):
    /// - it's older than the last time the activity list was opened (`activity_read_at`), or
    /// - it happened on a list before you joined it (accepting an invitation
    ///   doesn't bring in everything that was there as news), or
    /// - it's about a to-do you've opened since (your read marker for it).
    public func activity(limit: Int = 50) throws -> [ActivityItem] {
        var items = try activityItems(limit: limit)
        let me = try currentUserID() ?? ""
        let readAt = ISO8601DateFormatter().date(from: try setting("activity_read_at")) ?? .distantPast
        let (joined, seen) = try read { db -> ([String: Date], [String: Date]) in
            var joined: [String: Date] = [:]
            for m in try MembershipRecord.filter(Column("user_id") == me).fetchAll(db) {
                if let at = UUIDv7.date(of: m.id) { joined[m.listID] = at }
            }
            // Lists in a shared folder: joined when you joined the folder.
            let folders = try FolderMembershipRecord.filter(Column("user_id") == me).fetchAll(db)
            for f in folders {
                guard let at = UUIDv7.date(of: f.id) else { continue }
                for l in try ListRecord.filter(Column("shared_folder_id") == f.sharedFolderID).fetchAll(db) where joined[l.id] == nil {
                    joined[l.id] = at
                }
            }
            var seen: [String: Date] = [:]
            for r in try ReadMarkerRecord.filter(Column("user_id") == me).fetchAll(db) {
                if let at = UUIDv7.date(of: r.readThroughID) { seen[r.taskID] = at }
            }
            return (joined, seen)
        }
        for i in items.indices {
            let item = items[i]
            let beforeJoining = item.kind != .invited && item.listID.flatMap { joined[$0] }.map { item.at <= $0 } == true
            let opened = item.taskID.flatMap { seen[$0] }.map { item.at <= $0 } == true
            items[i].unread = item.at > readAt && !beforeJoining && !opened
        }
        return items
    }

    private func activityItems(limit: Int) throws -> [ActivityItem] {
        let me = try currentUserID() ?? ""
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        func date(_ s: String?) -> Date? { s.flatMap { iso.date(from: $0) ?? ISO8601DateFormatter().date(from: $0) } }

        // Only lists I've accepted: an invitation's list is downloaded but hidden.
        let open = Set(try lists().map(\.id))
        return try read { db in
            var items: [ActivityItem] = []
            var titles: [String: String] = [:]
            var done: Set<String> = []
            for t in try TaskRecord.fetchAll(db) where open.contains(t.listID) {
                titles[t.id] = t.title
                if t.completed { done.insert(t.id) }
                if let by = t.createdByID, by != me, let at = UUIDv7.date(of: t.id) {
                    items.append(ActivityItem(kind: .created, actorID: by, at: at, taskID: t.id, listID: t.listID, text: t.title, via: t.createdVia))
                }
                if t.completed, let by = t.completedByID, by != me, let at = date(t.completedAt) {
                    items.append(ActivityItem(kind: .completed, actorID: by, at: at, taskID: t.id, listID: t.listID, text: t.title, via: t.completedVia))
                }
                // Assigned to me by someone else (the latest assignment; rows from before v16 have no time).
                if t.assigneeID == me, let by = t.assignedByID, by != me, let at = date(t.assignedAt) {
                    items.append(ActivityItem(kind: .assigned, actorID: by, at: at, taskID: t.id, listID: t.listID, text: t.title, via: t.assignedVia))
                }
            }
            // Someone else joined one of my lists: their membership, accepted (not the owner's own).
            // Its time is the membership's id: when they were invited, or joined by the link.
            for m in try MembershipRecord.filter(Column("status") == "accepted").fetchAll(db)
            where m.userID != me && m.role != "owner" && open.contains(m.listID) {
                if let at = UUIDv7.date(of: m.id) {
                    items.append(ActivityItem(kind: .joined, actorID: m.userID, at: at, taskID: nil, listID: m.listID, text: ""))
                }
            }
            let myName = try UserRecord.fetchOne(db, key: me)?.name ?? ""
            var comments: [String: Int] = [:]
            for c in try CommentRecord.fetchAll(db) where open.contains(c.listID) {
                comments[c.taskID, default: 0] += 1
                guard c.authorID != me else { continue }
                if let at = UUIDv7.date(of: c.id) {
                    // "@John" in a comment tells John: it shows as "mentioned you", not "commented".
                    let mentionsMe = !myName.isEmpty && !Mention.inComment(c.text, names: [myName]).isEmpty
                    items.append(ActivityItem(kind: mentionsMe ? .mentioned : .commented, actorID: c.authorID, at: at, taskID: c.taskID, listID: c.listID, text: c.text, via: c.createdVia))
                }
            }
            for m in try MembershipRecord.filter(Column("user_id") == me && Column("status") == "pending").fetchAll(db) {
                if let at = UUIDv7.date(of: m.id) {
                    let title = try ListRecord.fetchOne(db, key: m.listID)?.title ?? String(localized: "a list")
                    var item = ActivityItem(kind: .invited, actorID: m.invitedByID, at: at, taskID: nil, listID: m.listID, text: title)
                    item.membershipID = m.id
                    items.append(item)
                }
            }
            for m in try FolderMembershipRecord.filter(Column("user_id") == me && Column("status") == "pending").fetchAll(db) {
                if let at = UUIDv7.date(of: m.id) {
                    let title = try SharedFolderRecord.fetchOne(db, key: m.sharedFolderID)?.title ?? String(localized: "a folder")
                    var item = ActivityItem(kind: .invited, actorID: m.invitedByID, at: at, taskID: nil, listID: nil, text: title)
                    item.membershipID = m.id
                    items.append(item)
                }
            }
            var listTitles: [String: String] = [:]
            for l in try ListRecord.fetchAll(db) { listTitles[l.id] = l.isInbox ? String(localized: "Inbox") : l.title }
            for i in items.indices {
                items[i].taskTitle = items[i].taskID.flatMap { titles[$0] }
                items[i].taskDone = items[i].taskID.map { done.contains($0) } ?? false
                items[i].taskComments = items[i].taskID.flatMap { comments[$0] } ?? 0
                items[i].listTitle = items[i].kind == .invited ? items[i].text : items[i].listID.flatMap { listTitles[$0] }
            }
            return Array(items.sorted { $0.at > $1.at }.prefix(limit))
        }
    }

    /// Activity not seen yet (the rule is on `activity()`).
    public func unreadActivityCount() throws -> Int {
        try activity(limit: 500).filter(\.unread).count
    }

    /// The newest thing someone else did on a to-do (added, completed or
    /// commented on it): opening the to-do after that has something to mark seen.
    public func latestActivity(onTask taskID: String) throws -> Date? {
        let me = try currentUserID() ?? ""
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return try read { db in
            var dates: [Date] = []
            if let t = try TaskRecord.fetchOne(db, key: taskID) {
                if t.createdByID != nil, t.createdByID != me, let at = UUIDv7.date(of: t.id) { dates.append(at) }
                if t.completed, t.completedByID != nil, t.completedByID != me, let s = t.completedAt,
                   let at = iso.date(from: s) ?? ISO8601DateFormatter().date(from: s) { dates.append(at) }
            }
            for c in try CommentRecord.filter(Column("task_id") == taskID).fetchAll(db) where c.authorID != me {
                if let at = UUIDv7.date(of: c.id) { dates.append(at) }
            }
            return dates.max()
        }
    }

    public struct Conversation: Sendable {
        public let task: TaskRecord
        public let comments: [CommentRecord]
        public let unread: Int
    }

    /// Every to-do with comments, the most recently commented first.
    public func conversations() throws -> [Conversation] {
        let byTask = Dictionary(grouping: try fetchAll(CommentRecord.self), by: \.taskID)
        return try byTask.compactMap { taskID, comments -> Conversation? in
            guard let task = try fetch(TaskRecord.self, id: taskID) else { return nil }
            return Conversation(task: task, comments: comments.sorted { $0.id < $1.id }, unread: try unreadCount(forTask: taskID))
        }
        .sorted { ($0.comments.last?.id ?? "") > ($1.comments.last?.id ?? "") }
    }
}
