import Foundation

/// Presence (ephemeral, never stored): who else has a list open, which item
/// each has open, and whether they're idle. The app tells it what it has open
/// and when it goes idle; it joins the list's topic (`list:<id>`,
/// WxWeb.ListChannel), pushes the open item and idleness, and reports the
/// people there (not counting this account) whenever that changes.
public actor ListPresence {
    public struct Person: Equatable, Sendable {
        public let userID: String
        /// The item they have open, if any.
        public let open: String?
        /// Every copy of theirs is in the background or untouched for a while.
        public var idle: Bool = false

        public init(userID: String, open: String?, idle: Bool = false) {
            self.userID = userID
            self.open = open
            self.idle = idle
        }
    }

    let transport: SocketTransport
    let me: String
    let onChange: @Sendable ([Person]) -> Void
    private var listID: String?
    private var taskID: String?
    private var idle = false
    private var listening: Task<Void, Never>?

    public init(transport: SocketTransport, me: String, onChange: @escaping @Sendable ([Person]) -> Void) {
        self.transport = transport
        self.me = me
        self.onChange = onChange
    }

    /// What this copy has open: a list (or none) and an item in it (or none).
    public func open(listID: String?, taskID: String?) async {
        if listID != self.listID {
            if let old = self.listID {
                listening?.cancel()
                try? await transport.leave("list:\(old)")
            }
            self.listID = listID
            self.taskID = nil
            onChange([])
            guard let listID else { return }
            let topic = "list:\(listID)"
            let stream = await transport.subscribe(topic)
            let me = me, onChange = onChange
            listening = Task {
                for await message in stream where message.event == "presence" {
                    onChange(Self.people(message.payload, except: me))
                }
            }
            do { try await transport.join(topic) } catch { return }
            // A new list's topic starts active: say so if this copy is idle.
            if idle { _ = try? await transport.push(topic, event: "idle", payload: ["idle": .bool(true)]) }
        }
        guard let listID, taskID != self.taskID else { return }
        self.taskID = taskID
        _ = try? await transport.push("list:\(listID)", event: "open", payload: ["task_id": taskID.map(JSONValue.string) ?? .null])
    }

    /// This copy went idle (in the background, or untouched for a while) or came back.
    public func setIdle(_ idle: Bool) async {
        guard idle != self.idle else { return }
        self.idle = idle
        guard let listID else { return }
        _ = try? await transport.push("list:\(listID)", event: "idle", payload: ["idle": .bool(idle)])
    }

    static func people(_ payload: JSONValue, except me: String) -> [Person] {
        (payload["people"]?.arrayValue ?? []).compactMap { p in
            guard let id = p["user_id"]?.stringValue, id != me else { return nil }
            return Person(userID: id, open: p["open"]?.stringValue, idle: p["idle"]?.boolValue == true)
        }
    }
}
