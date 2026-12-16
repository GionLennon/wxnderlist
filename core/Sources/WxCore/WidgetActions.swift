import Foundation

/// What a widget's buttons do (complete a to-do) without the app running.
/// The widget can't open the database, so:
/// - the app leaves the server address and its token in the app group
///   (`widget-auth.json`, readable only by our app and its extensions);
/// - completing tells the server directly (with the to-do's revision, and a
///   retry on a 409), and queues the action so the app applies it too if the
///   network call didn't go through;
/// - the snapshot drops the row right away so the widget updates at once.
public enum WidgetActions {
    public struct Auth: Codable, Sendable, Equatable {
        public var server: String
        public var token: String
        public init(server: String, token: String) {
            self.server = server
            self.token = token
        }
    }

    static func folder(base: URL?) -> URL? {
        (base ?? SharedInbox.groupContainer(SharedInbox.appGroup))
    }

    public static func saveAuth(_ auth: Auth?, base: URL? = nil) {
        guard let url = folder(base: base)?.appendingPathComponent("widget-auth.json") else { return }
        guard let auth else { try? FileManager.default.removeItem(at: url); return }
        if loadAuth(base: base) == auth { return }
        try? JSONEncoder().encode(auth).write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    public static func loadAuth(base: URL? = nil) -> Auth? {
        guard let url = folder(base: base)?.appendingPathComponent("widget-auth.json"), let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(Auth.self, from: data)
    }

    // MARK: Queue

    static func queueURL(base: URL?) -> URL? { folder(base: base)?.appendingPathComponent("widget-completed.json") }

    public static func queued(base: URL? = nil) -> [String] {
        guard let url = queueURL(base: base), let data = try? Data(contentsOf: url) else { return [] }
        return (try? JSONDecoder().decode([String].self, from: data)) ?? []
    }

    static func setQueue(_ ids: [String], base: URL?) {
        guard let url = queueURL(base: base) else { return }
        if ids.isEmpty { try? FileManager.default.removeItem(at: url) } else { try? JSONEncoder().encode(ids).write(to: url, options: .atomic) }
    }

    /// Completes a to-do from a widget. Returns true when the server took it.
    @discardableResult
    public static func complete(_ taskID: String, base: URL? = nil, transport: (any ApiTransport)? = nil) async -> Bool {
        setQueue(Array(Set(queued(base: base) + [taskID])).sorted(), base: base)
        if var snapshot = WidgetSnapshot.load(base: base) {
            snapshot.remove(taskID)
            snapshot.save(base: base)
        }
        let client: (any ApiTransport)?
        if let transport { client = transport }
        else if let auth = loadAuth(base: base), let url = URL(string: auth.server) { client = HTTPTransport(baseURL: url, token: auth.token) }
        else { client = nil }
        guard let client else { return false }
        for _ in 0..<3 {
            do {
                let reply = try await client.request("GET", "/tasks", ["ids": .string(taskID)])
                guard let task = reply["objects"]?.arrayValue?.first, let revision = task["revision"]?.intValue else { return false }
                if task["completed"]?.boolValue == true { return true }
                _ = try await client.request("PUT", "/tasks/\(taskID)", ["revision": .number(Double(revision)), "completed": .bool(true)])
                return true
            } catch let error as ApiError where error.status == 409 {
                continue
            } catch {
                return false
            }
        }
        return false
    }
}

extension SyncEngine {
    /// Applies completions made in widgets (whether or not they reached the server).
    @discardableResult
    public func applyWidgetActions(base: URL? = nil) throws -> Int {
        let ids = WidgetActions.queued(base: base)
        var applied = 0
        for id in ids {
            // One that can't be ticked any more (it became a page or a link, say) doesn't stop the rest.
            if let task = try store.fetch(TaskRecord.self, id: id), task.isTodo, !task.completed {
                try completeTask(id, true)
                applied += 1
            }
        }
        WidgetActions.setQueue([], base: base)
        return applied
    }
}
