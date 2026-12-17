import Foundation

/// How an agent is drawn wherever a person's avatar would be: people stay round; an agent is a
/// rounded hexagon in its colour with two eyes, in the same 20×20 slot. Its
/// status (queued, working) shapes only the eyes, and they move only while it's at
/// work on the to-do now (AgentWorkState.liveUntil); done or handed back, the
/// person's avatar is there instead. Everything here is on a 20-unit grid,
/// y down, scaled uniformly by whoever draws it. fixtures/agent-avatar.json
/// holds the cases, shared with `Wx.AgentColors` and assets/js/agent_avatar.js.
public enum AgentAvatar {
    /// The hexagon's outline on the 20-unit grid (also as `hexagonPath`, for SVG).
    public enum Segment: Equatable, Sendable {
        case move(Double, Double)
        case line(Double, Double)
        /// A quadratic curve: control point, then end point.
        case quad(Double, Double, Double, Double)
        case close
    }

    public static let hexagonPath = "M18.66 13q0 2-1.73 3l-5.2 3q-1.73 1-3.46 0l-5.2-3q-1.73-1-1.73-3l0-6q0-2 1.73-3l5.2-3q1.73-1 3.46 0l5.2 3q1.73 1 1.73 3z"

    /// `hexagonPath` in absolute coordinates.
    public static let hexagon: [Segment] = [
        .move(18.66, 13), .quad(18.66, 15, 16.93, 16), .line(11.73, 19), .quad(10, 20, 8.27, 19),
        .line(3.07, 16), .quad(1.34, 15, 1.34, 13), .line(1.34, 7), .quad(1.34, 5, 3.07, 4),
        .line(8.27, 1), .quad(10, 0, 11.73, 1), .line(16.93, 4), .quad(18.66, 5, 18.66, 7), .close,
    ]

    /// How far in from the grid's edge the hexagon's flat sides are (left and right).
    public static let hexagonInset = 1.34

    /// `hexagon` scaled into a square frame (x, y its top-left corner, y down).
    public static func hexagon(x: Double, y: Double, side: Double) -> [Segment] {
        let s = side / 20
        return hexagon.map { segment in
            switch segment {
            case let .move(a, b): .move(x + a * s, y + b * s)
            case let .line(a, b): .line(x + a * s, y + b * s)
            case let .quad(c, d, a, b): .quad(x + c * s, y + d * s, x + a * s, y + b * s)
            case .close: .close
            }
        }
    }

    /// One eye: a capsule, drawn as a rounded rect centred on (cx, cy) with these
    /// half extents and corner radius (a vertical stroke open, a horizontal one
    /// mid-blink, a dot while working).
    public struct Eye: Equatable, Sendable {
        public var cx, cy, halfWidth, halfHeight, radius: Double
        public init(cx: Double, cy: Double, halfWidth: Double, halfHeight: Double, radius: Double) {
            self.cx = cx; self.cy = cy; self.halfWidth = halfWidth; self.halfHeight = halfHeight; self.radius = radius
        }
        /// The rect on the 20-unit grid: x, y (top), width, height.
        public var rect: (x: Double, y: Double, width: Double, height: Double) {
            (cx - halfWidth, cy - halfHeight, halfWidth * 2, halfHeight * 2)
        }
    }

    /// How long each loop takes, in seconds.
    public static let queuedLoop = 4.6
    public static let workingLoop = 1.38

    /// The eyes still: two upright strokes (queued, and an agent shown with no
    /// status: in menus, the sharing sheet, a detail's header), or two dots (working).
    public static func stillEyes(_ status: AgentWorkStatus?) -> [Eye] {
        if status == .working { return [dot(7.35, 10), dot(12.65, 10)] }
        return [Eye(cx: 7.35, cy: 9.55, halfWidth: 0.95, halfHeight: 1.9, radius: 0.95),
                Eye(cx: 12.65, cy: 9.55, halfWidth: 0.95, halfHeight: 1.9, radius: 0.95)]
    }

    /// The two eyes `t` seconds into the animation (any clock: only the loops'
    /// phase matters), `phase` (0..<1, from `phase(agent:task:)`) of a loop further
    /// on, so each avatar moves on its own. Reduced motion, or no status: still.
    public static func eyes(_ status: AgentWorkStatus?, t: Double, reducedMotion: Bool, phase: Double = 0) -> [Eye] {
        guard let status, !reducedMotion else { return stillEyes(status) }
        switch status {
        case .queued: return glance(t + phase * queuedLoop)
        case .working: return swap(t + phase * workingLoop)
        }
    }

    /// Where in its loop an avatar's eyes are, as a fraction (0..<1): from a stable
    /// hash of the agent and the to-do it's on (the agent alone where there's no
    /// to-do), so avatars side by side look and blink out of step, yet one avatar
    /// stays put across redraws and reused cells and is the same on every device.
    /// Never a random number made by a view. fixtures/agent-avatar.json's "phases".
    public static func phase(agent: String, task: String?) -> Double {
        let key = task.map { agent + " " + $0 } ?? agent
        return Double(StableHash.fnv1a(key) % 1_000_000) / 1_000_000
    }

    /// Whether the eyes move at `now`: only while the agent is at work on the to-do now
    /// (`liveUntil`, AgentWorkState), and motion isn't reduced. Waiting, or working with
    /// nothing done lately: still (a perpetual animation would say something's happening
    /// when nothing is). Drawers run their clock only then, only while on screen, and stop
    /// it at `liveUntil`.
    public static func moves(_ status: AgentWorkStatus?, liveUntil: Date?, at now: Date, reducedMotion: Bool) -> Bool {
        status == .working && AgentWorkState.isLive(liveUntil, at: now) && !reducedMotion
    }

    /// Queued, "glance": both eyes look around together, one blink a loop
    /// (closing in 85 ms, opening in 130). The design's shader, as geometry.
    static func glance(_ t: Double) -> [Eye] {
        let seconds = mod(t + 0.62, queuedLoop)
        let phase = seconds * 2 * .pi / queuedLoop
        let glance = sin(phase + 0.24 * sin(2 * phase - 0.4))
        let lift = 0.88 * sin(2 * phase - 0.58) + 0.38 * cos(phase + 0.4)
        let gaze = (x: 1.95 * glance, y: lift)
        let blink = smoothstep(2.05, 2.135, seconds) * (1 - smoothstep(2.135, 2.265, seconds))
        let radius = mix(0.98, 0.57, blink)
        return [-1.0, 1.0].map { side in
            let interest = side * glance
            let halfHeight = (0.95 + 0.23 * interest + 0.12 * lift) * (1 - blink)
            // The shader's y is up, from the bottom: ours is down.
            return Eye(cx: 10 + gaze.x + side * 2.65, cy: 20 - (10.35 + gaze.y + 0.25 * interest),
                       halfWidth: 0.62 * blink + radius, halfHeight: halfHeight + radius, radius: radius)
        }
    }

    /// Working, "eye swap": two dots trade places on mirrored arcs, easing for
    /// 870 ms, then holding for 510.
    static func swap(_ t: Double) -> [Eye] {
        let seconds = mod(t + 0.49, workingLoop)
        let angle = Double.pi * smoothstep(0, 0.87, seconds)
        let left = (x: -2.65 * cos(angle), y: 3.35 * sin(angle))
        return [dot(10 + left.x, 10 - left.y), dot(10 - left.x, 10 + left.y)]
    }

    static func dot(_ x: Double, _ y: Double) -> Eye { Eye(cx: x, cy: y, halfWidth: 1.3, halfHeight: 1.3, radius: 1.3) }
    static func mod(_ a: Double, _ b: Double) -> Double { let r = a.truncatingRemainder(dividingBy: b); return r < 0 ? r + b : r }
    static func mix(_ a: Double, _ b: Double, _ t: Double) -> Double { a + (b - a) * t }
    static func smoothstep(_ a: Double, _ b: Double, _ x: Double) -> Double {
        let t = min(max((x - a) / (b - a), 0), 1)
        return t * t * (3 - 2 * t)
    }

    /// What VoiceOver says and the tooltip shows: whose agent, its name, and
    /// its status ("Sam's Claude, working", "Waiting for Sam's Claude"). No
    /// owner (not one you can see): the name alone. A name that already says whose
    /// it is isn't said twice.
    public static func label(agent: String, owner: String?, status: AgentWorkStatus?) -> String {
        var name = agent
        if let first = owner?.split(separator: " ").first.map(String.init), !first.isEmpty,
           !agent.lowercased().hasPrefix(first.lowercased()) {
            name = first + "'s " + agent
        }
        switch status {
        case .queued: return String(localized: "Waiting for \(name)")
        case .working: return String(localized: "\(name), working")
        case nil: return name
        }
    }
}

/// An agent's colour: a key stored on the agent (`agent_color`, synced so every
/// member sees the same one), shaded per theme. Its owner picks it in
/// Settings ▸ Agents; a new agent gets the next one nobody uses yet.
public enum AgentColor: String, CaseIterable, Sendable {
    case violet, amber, teal, coral, blue, pink

    public var name: String { rawValue.prefix(1).uppercased() + rawValue.dropFirst() }

    /// The hexagon's fill, "#RRGGBB".
    public func hex(dark: Bool) -> String {
        switch (self, dark) {
        case (.violet, false): "#8968DF"
        case (.amber, false): "#CC841D"
        case (.teal, false): "#28998A"
        case (.coral, false): "#DB5D48"
        case (.blue, false): "#4989D5"
        case (.pink, false): "#CF5999"
        case (.violet, true): "#A792F2"
        case (.amber, true): "#E3A54A"
        case (.teal, true): "#52C2B1"
        case (.coral, true): "#F08672"
        case (.blue, true): "#7FB0EE"
        case (.pink, true): "#EB8CC0"
        }
    }

    /// The eyes, "#RRGGBB": white on light themes, nearly black on dark ones.
    public static func eyesHex(dark: Bool) -> String { dark ? "#1D2320" : "#FFFFFF" }

    /// The agent's colour: its key, or one from its id until its owner picks one.
    public static func of(key: String?, id: String) -> AgentColor {
        key.flatMap(AgentColor.init(rawValue:)) ?? fallback(id: id)
    }

    public static func of(_ user: UserRecord) -> AgentColor { of(key: user.agentColor, id: user.id) }

    static func fallback(id: String) -> AgentColor { allCases[Int(StableHash.fnv1a(id) % UInt64(allCases.count))] }

    /// The colour for a new agent: the one used least among `used` (the colours
    /// of the agents its owner sees), the first in order on a tie.
    public static func next(used: [AgentColor]) -> AgentColor {
        allCases.min { a, b in used.filter { $0 == a }.count < used.filter { $0 == b }.count } ?? .violet
    }

    /// "#RRGGBB" as 0...1 components.
    public static func rgb(_ hex: String) -> (r: Double, g: Double, b: Double) {
        let v = UInt32(hex.dropFirst(), radix: 16) ?? 0
        return (Double((v >> 16) & 0xFF) / 255, Double((v >> 8) & 0xFF) / 255, Double(v & 0xFF) / 255)
    }
}

/// An agent as an avatar draws it: its colour, its status (nil: still eyes), until
/// when its eyes move (AgentWorkState.liveUntil; nil: still) and what it's called aloud.
public struct AgentFace: Equatable, Sendable {
    public let color: AgentColor
    public let status: AgentWorkStatus?
    public let label: String
    public let liveUntil: Date?

    public init(color: AgentColor, status: AgentWorkStatus?, label: String, liveUntil: Date? = nil) {
        self.color = color
        self.status = status
        self.label = label
        self.liveUntil = liveUntil
    }
}

extension Store {
    /// The face for a member, if it's an agent (nil for a person, or someone not in the store).
    public func agentFace(for userID: String?, status: AgentWorkStatus? = nil, liveUntil: Date? = nil) -> AgentFace? {
        guard let userID, let user = (try? fetch(UserRecord.self, id: userID)) ?? nil, user.isAgent else { return nil }
        let owner = user.ownerID.flatMap { (try? fetch(UserRecord.self, id: $0)) ?? nil }
        return AgentFace(color: AgentColor.of(user), status: status, label: AgentAvatar.label(agent: user.name, owner: owner?.name, status: status),
                         liveUntil: liveUntil)
    }
}

/// Says an agent's status aloud once each time it changes on a to-do (VoiceOver):
/// not when a row is first drawn, not again when it's redrawn the same.
public struct AgentAnnouncements: Sendable {
    private var known: [String: AgentWorkStatus?] = [:]

    public init() {}

    /// The words to say for this to-do now, if any.
    public mutating func update(task: String, face: AgentFace?) -> String? {
        let status = face?.status
        defer { known[task] = status }
        guard let before = known[task], before != status, let face, status != nil else { return nil }
        return face.label
    }
}

/// Which avatar someone gets wherever a picture of them is drawn (rows, the Assign
/// menus and popovers, sharing, a detail's header): an agent its hexagon in its
/// colour, a person their round picture or initials. Every drawer asks this, so no
/// place can draw an agent round.
public enum AvatarKind: Equatable, Sendable {
    case agent(AgentColor)
    /// Round: their picture if they have one, else the initials of `name`.
    case person(name: String)

    /// For `user` (nil: not known here, drawn as `fallbackName`).
    public static func of(_ user: UserRecord?, fallbackName: String? = nil) -> AvatarKind {
        if let user, user.isAgent { return .agent(AgentColor.of(user)) }
        return .person(name: user?.name ?? fallbackName ?? "?")
    }
}

extension Store {
    /// The user to draw for `id`: their row here, else one of your own agents (Settings ▸
    /// Agents, as last fetched) that isn't on any list this device has synced yet (the Assign
    /// menus offer them; assigning adds them), so it's drawn as the agent it is.
    public func avatarUser(_ id: String?, ownAgents: [UserRecord] = []) -> UserRecord? {
        guard let id else { return nil }
        if let user = (try? fetch(UserRecord.self, id: id)) ?? nil { return user }
        return ownAgents.first { $0.id == id }
    }
}
