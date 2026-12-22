import Foundation
import GRDB

/// Who a list or a shared folder is shared with, besides you: the mark on its row in the sidebar.
/// `fixtures/share_mark.json` holds the cases, shared with `Wx.ShareMark`.
public enum ShareMark: String, Sendable, Equatable {
    case people, agents, both

    /// `people` and `agents`: how many of each have joined, without you. A shared folder with
    /// no one else in it still shows the person.
    public init?(people: Int, agents: Int, folder: Bool = false) {
        switch (people > 0, agents > 0) {
        case (true, true): self = .both
        case (true, false): self = .people
        case (false, true): self = .agents
        case (false, false):
            guard folder else { return nil }
            self = .people
        }
    }

    /// Its drawing (`WxIcon`), 16 high.
    public var symbol: String {
        switch self {
        case .people: "person.crop.circle.16"
        case .agents: "agents.outline.16"
        case .both: "person.agents.16"
        }
    }

    /// How wide the drawing is: the person and the agent overlap a little.
    public var width: Double { self == .both ? 27 : 16 }
}

extension Store {
    /// Every shared list's and shared folder's mark by its id, in two queries. Your own agents
    /// count here (`memberCounts`, which says what is private to you, leaves them out).
    public func shareMarks() throws -> [String: ShareMark] {
        let me = try currentUserID() ?? ""
        return try read { db in
            var marks: [String: ShareMark] = [:]
            for (table, column, folder) in [("list_memberships", "list_id", false), ("folder_memberships", "shared_folder_id", true)] {
                let rows = try Row.fetchAll(db, sql: """
                    SELECT m.\(column) AS id,
                        SUM(m.user_id <> ? AND COALESCE(u.kind, '') <> 'agent') AS people,
                        SUM(m.user_id <> ? AND COALESCE(u.kind, '') = 'agent') AS agents
                    FROM \(table) m LEFT JOIN users u ON u.id = m.user_id
                    WHERE m.status = 'accepted' GROUP BY m.\(column)
                    """, arguments: [me, me])
                for row in rows { marks[row["id"]] = ShareMark(people: row["people"], agents: row["agents"], folder: folder) }
            }
            return marks
        }
    }
}
