import Foundation

/// A sample of a local action. All distances are relative to the control's own geometry.
/// The X and star are siblings of their backgrounds to avoid compounding transforms.
public struct ActionMotion: Sendable {
    public static let duration = 0.32
    public static let settled = ActionMotion(milliseconds: duration * 1000)
    private let ms: Double

    public init(milliseconds: Double) { ms = milliseconds }
    public init(since start: Date?, now: Date = Date()) {
        self = start.map { Self(milliseconds: now.timeIntervalSince($0) * 1000) } ?? .settled
    }

    public enum Action: Hashable { case check(String), star(String) }

    /// Scoped to a session, so a reordered row can resume an action without replaying it on sync.
    public struct Starts {
        private var times: [Action: Date] = [:]
        public init() {}

        public mutating func begin(_ action: Action, at now: Date = Date()) {
            begin([action], at: now)
        }

        public mutating func begin(_ actions: [Action], at now: Date = Date()) {
            times = times.filter { now.timeIntervalSince($0.value) < duration }
            for action in actions { times[action] = now }
        }

        public func start(_ action: Action, at now: Date = Date()) -> Date? {
            guard let date = times[action], now.timeIntervalSince(date) < duration else { return nil }
            return date
        }
    }

    private func ease(_ from: Double, _ to: Double) -> Double {
        let t = min(1, max(0, (ms - from) / (to - from)))
        return 1 - (1 - t) * (1 - t) * (1 - t)
    }

    private func track(_ keys: (Double, Double)...) -> Double {
        var previous = keys[0]
        for (time, value) in keys.dropFirst() {
            if ms < time { return previous.1 + (value - previous.1) * ease(previous.0, time) }
            previous = (time, value)
        }
        return previous.1
    }

    public var boxScale: Double { track((0, 0.65), (176, 1.1), (320, 1)) }
    public var boxTurn: Double { track((0, -7), (176, 3), (320, 0)) }
    public var crossScale: Double { track((75, 0.85), (175, 1.045), (265, 1)) }
    public var crossOpacity: Double { ease(75, 131) }
    public var strike: Double { ease(90, 255) }

    /// Keep a long ribbon's tip inside its surface, even on a tightly cropped detail header.
    public func stretch(height: Double, room: Double) -> Double {
        let peak = 1 + min(0.07, max(0, room) / max(1, height))
        return track((15, 0.04), (128, peak), (190, 0.982), (240, 1))
    }

    // The star's parts take 240 ms, a quarter less than the checkbox, so a starred row moves sooner (design feedback, Dec 17).
    public var clothOpacity: Double { ease(15, 49) }
    public var starScale: Double { track((75, 0.85), (143, 1.08), (199, 0.995), (233, 1)) }
    public var starTurn: Double { track((75, -5), (143, 2), (233, 0)) }
    public var starOpacity: Double { ease(75, 116) }
}
