import Foundation

/// Who has each to-do open, and since when: what a row's presence capsule is drawn from.
/// Kept by the app beside `ListPresence`'s people (the session's state, never a view's):
/// `updated` records each arrival and departure at the time it's seen, `pruned` lets go
/// of what has finished leaving. Times are seconds (any clock, the same one throughout).
/// fixtures/presence-capsule.json's "timeline" cases; `Wx.PresenceTimeline` is the web's.
public struct PresenceTimeline: Equatable, Sendable {
    public struct Viewer: Equatable, Sendable, Codable {
        public let user: String
        public var joined: Double
        public var left: Double?
        public init(user: String, joined: Double, left: Double? = nil) {
            self.user = user; self.joined = joined; self.left = left
        }
    }

    /// One to-do's: its viewers in the order they came (the newest drawn last, on the right),
    /// when the capsule appeared, and when the last one left (it then fades away whole).
    public struct Capsule: Equatable, Sendable, Codable {
        public var viewers: [Viewer]
        public var appeared: Double
        public var vanished: Double?
        public init(viewers: [Viewer], appeared: Double, vanished: Double? = nil) {
            self.viewers = viewers; self.appeared = appeared; self.vanished = vanished
        }
    }

    /// "Already there": people found on opening a list appear as they are, without arriving.
    public static let longAgo = 0.0
    /// How long after opening a list its people count as already there.
    public static let settle = 1.0

    public private(set) var listID: String?
    public private(set) var settleUntil = 0.0
    public private(set) var capsules: [String: Capsule] = [:]

    public init() {}

    /// A list was opened (or none is): call it then, not only when people change. Alone on a
    /// list nothing else tells the timeline, and the first person to come would be taken for
    /// one already there when it opened (no animation). Unchanged if it's the same list.
    public func opened(listID: String?, at now: Double) -> PresenceTimeline {
        listID == self.listID ? self : updated(people: [], listID: listID, at: now)
    }

    /// The people on the open list now (`ListPresence.Person`: who, and what they have open).
    public func updated(people: [(user: String, open: String?)], listID: String?, at now: Double) -> PresenceTimeline {
        var next = self
        if listID != self.listID {
            next = PresenceTimeline()
            next.listID = listID
            next.settleUntil = now + Self.settle
        }
        let settling = now < next.settleUntil
        var open: [String: [String]] = [:]
        var order: [String] = []
        for p in people {
            guard let task = p.open else { continue }
            if open[task] == nil { order.append(task) }
            if open[task]?.contains(p.user) != true { open[task, default: []].append(p.user) }
        }
        for task in next.capsules.keys.sorted() + order.filter({ next.capsules[$0] == nil }) {
            let users = open[task] ?? []
            var capsule = next.capsules[task]
            if capsule == nil || (capsule?.vanished != nil && !users.isEmpty) {
                if users.isEmpty { continue }
                capsule = Capsule(viewers: [], appeared: settling ? Self.longAgo : now)
            }
            guard var c = capsule, c.vanished == nil else { continue }
            for i in c.viewers.indices where c.viewers[i].left == nil && !users.contains(c.viewers[i].user) {
                c.viewers[i].left = now
            }
            for user in users {
                if let i = c.viewers.firstIndex(where: { $0.user == user }) {
                    guard c.viewers[i].left != nil else { continue }
                    c.viewers.remove(at: i)
                }
                c.viewers.append(Viewer(user: user, joined: c.appeared == now || settling ? c.appeared : now))
            }
            if users.isEmpty { c.vanished = now }
            next.capsules[task] = c
        }
        return next
    }

    /// Without what has finished leaving: viewers gone for `PresenceCapsule.leave`, capsules
    /// vanished for `PresenceCapsule.vanish`.
    public func pruned(at now: Double) -> PresenceTimeline {
        var next = self
        for (task, c) in capsules {
            if let v = c.vanished {
                if now - v >= PresenceCapsule.vanish { next.capsules[task] = nil }
                continue
            }
            next.capsules[task]?.viewers = c.viewers.filter { v in v.left.map { now - $0 < PresenceCapsule.leave } ?? true }
        }
        return next
    }

    /// When `pruned` next has something to let go of.
    public var nextPrune: Double? {
        capsules.values.flatMap { c -> [Double] in
            if let v = c.vanished { return [v + PresenceCapsule.vanish] }
            return c.viewers.compactMap { $0.left.map { $0 + PresenceCapsule.leave } }
        }.min()
    }
}

/// The presence capsule on a to-do's row: when someone else has it open, a 22-point
/// capsule in the checkbox's colour with one pair of eyes and the viewers' 16-point
/// avatars (3 points overlapping, a 1-point ring in the capsule's colour between them).
/// Its colours are the theme's (`colors`). It scales and fades in, the eyes opening toward the title;
/// each viewer who arrives while the list is open (the first once the capsule is in, later ones
/// as they pop in on the right) gets a look: the eyes glance at the avatars (0–180 ms), blink
/// (340–400 ms) and look back (435–540 ms). People already there when the list opened get none.
/// A viewer leaving shrinks and fades as the capsule closes up; the last
/// one leaving takes the capsule with it. Nothing loops. Reduced motion: fades only.
/// Points, y down, from the capsule's top-left. fixtures/presence-capsule.json;
/// assets/js/presence_capsule.js draws the same.
public enum PresenceCapsule {
    public static let height = 22.0
    public static let eyesOnly = 23.0
    public static let avatarX = 22.0
    public static let avatarSide = 16.0
    public static let step = 13.0
    public static let firstAvatar = 18.0
    public static let separator = 1.0
    static let eyeCenters = [7.5, 15.25]
    static let eyeY = 11.0
    static let whiteWidth = 7.0, whiteHeight = 10.5, closedHeight = 1.5
    static let pupilWidth = 3.85, pupilHeight = 6.0, closedWidth = 6.0
    /// Where the pupils look, from the white's centre: the title (left), or the avatars (right).
    static let title = -0.575, glance = 1.175

    static let appear = 0.28, appearFade = 0.16, eyesOpenFrom = 0.08, eyesOpen = 0.16
    public static let vanish = 0.22
    static let join = 0.26, pop = 0.3, popFade = 0.12
    public static let leave = 0.24
    static let leaveFade = 0.18, reducedFade = 0.15
    static let glanceEnd = 0.18, closeFrom = 0.34, closed = 0.4, openFrom = 0.435, glanceDone = 0.54

    /// Its colours, every one a theme variable: the capsule is the empty checkbox's
    /// (`fill.base`, also the ring between avatars). The eyes are light with dark pupils in
    /// every theme: the whites `bg.raised` and the pupils `fg.primary` on a light set, the
    /// other way round on a dark one. Shut, an eye is a line in `fg.primary`, which stands
    /// out from the capsule in both (`pupil(_:open:)`).
    public struct Colors: Equatable, Sendable {
        public let capsule, white, pupil, line: String
    }

    public static func colors(_ c: ColorSet.Colors) -> Colors {
        Colors(capsule: c.fillBase, white: c.dark ? c.fgPrimary : c.bgRaised, pupil: c.dark ? c.bgRaised : c.fgPrimary, line: c.fgPrimary)
    }

    /// The pupil's colour as the eye opens (`Eye.whiteOpacity`): the line's when shut, the pupil's when open.
    public static func pupil(_ colors: Colors, open: Double) -> String {
        colors.pupil == colors.line ? colors.pupil : ColorSystem.M.mix(colors.line, colors.pupil, open)
    }

    public struct Eye: Equatable, Sendable {
        public var cx, cy, whiteWidth, whiteHeight, whiteOpacity, pupilX, pupilWidth, pupilHeight: Double
    }

    public struct Avatar: Equatable, Sendable {
        public var user: String
        /// Its left edge from the capsule's (its top is 3 down).
        public var x, scale, opacity: Double
    }

    public struct Frame: Equatable, Sendable {
        public var width, scale, opacity: Double
        public var eyes: [Eye]
        public var avatars: [Avatar]
    }

    /// The capsule's width with k avatars (0: the eyes alone).
    public static func width(avatars k: Int) -> Double {
        k <= 0 ? eyesOnly : eyesOnly + firstAvatar + step * Double(k - 1)
    }

    /// How many of n avatars fit in `room` points: n down to 0 (the eyes alone); -1 when not even those do.
    public static func avatarsFitting(_ n: Int, room: Double) -> Int {
        for k in stride(from: n, through: 0, by: -1) where width(avatars: k) <= room { return k }
        return -1
    }

    /// RowMeta's steps for a row with `viewers` people here: a step with presence in full
    /// becomes one per avatar count, all of them first, one fewer each time; its icon form
    /// is the eyes alone (0). Rows draw the first that fits.
    public static func steps(_ steps: [[RowIndicator: RowMeta.Form]], viewers: Int) -> [(forms: [RowIndicator: RowMeta.Form], avatars: Int)] {
        steps.flatMap { forms -> [(forms: [RowIndicator: RowMeta.Form], avatars: Int)] in
            switch forms[.here] {
            case .full?: stride(from: max(viewers, 1), through: 1, by: -1).map { (forms, $0) }
            default: [(forms, 0)]
            }
        }
    }

    /// What the hover and screen readers say.
    public static func label(names: [String]) -> String {
        guard let last = names.last else { return "" }
        if names.count == 1 { return "\(last) has it open" }
        return names.dropLast().joined(separator: ", ") + " and \(last) have it open"
    }

    static func stays(_ c: PresenceTimeline.Capsule, _ v: PresenceTimeline.Viewer) -> Bool {
        v.left == nil || v.left == c.vanished
    }

    /// When nothing in it moves any more: drawers redraw until then, and stop.
    public static func settlesAt(_ c: PresenceTimeline.Capsule, reducedMotion reduced: Bool) -> Double {
        var at = c.appeared + (reduced ? reducedFade : appear)
        if let v = c.vanished { at = max(at, v + (reduced ? reducedFade : vanish)) }
        for v in c.viewers {
            if v.joined > c.appeared { at = max(at, v.joined + (reduced ? reducedFade : glanceDone)) }
            if !stays(c, v), let left = v.left { at = max(at, left + (reduced ? reducedFade : leave)) }
        }
        if !reduced, let last = looks(c).last { at = max(at, last + glanceDone) }
        return at
    }

    /// When each look starts: the first viewer's once the capsule is in (it arrived while the list
    /// was open), each later viewer's as they join. In order. None for people already there.
    static func looks(_ c: PresenceTimeline.Capsule) -> [Double] {
        var starts = c.appeared > PresenceTimeline.longAgo ? [c.appeared + appear] : []
        starts += c.viewers.map(\.joined).filter { $0 > c.appeared }
        return starts.sorted()
    }

    /// The eyes: openness (0 shut, 1 open) and where the pupils look. The latest look started
    /// leads the gaze, from wherever an earlier one had it; a blink still under way finishes.
    static func eyes(_ c: PresenceTimeline.Capsule, at now: Double, reduced: Bool) -> (open: Double, gaze: Double) {
        if reduced { return (1, title) }
        var open = easeOut(clamp((now - c.appeared - eyesOpenFrom) / eyesOpen))
        let starts = looks(c)
        for start in starts where start <= now { open = min(open, look(now - start, from: title).open) }
        return (open, gaze(looks: starts, at: now))
    }

    /// Where the pupils are at `now`: the latest look started, from where the earlier ones had them then.
    static func gaze(looks starts: [Double], at now: Double) -> Double {
        guard let last = starts.last(where: { $0 <= now }) else { return title }
        return look(now - last, from: gaze(looks: starts.filter { $0 < last }, at: last)).gaze
    }

    /// One look, `s` seconds in, starting with the pupils at `from`: glance, blink, look back.
    static func look(_ s: Double, from: Double) -> (open: Double, gaze: Double) {
        if s < glanceEnd { return (1, mix(from, glance, easeInOut(s / glanceEnd))) }
        if s < closeFrom { return (1, glance) }
        if s < closed { return (1 - easeIn((s - closeFrom) / (closed - closeFrom)), glance) }
        if s < openFrom { return (0, glance) }
        if s < glanceDone {
            let p = (s - openFrom) / (glanceDone - openFrom)
            return (easeOut(p), mix(glance, title, easeInOut(p)))
        }
        return (1, title)
    }

    /// The capsule `now`: its width, and its scale and opacity about its centre; the two
    /// eyes; each avatar drawn (scale and opacity about its own centre). At most `maxAvatars`
    /// of those staying (the first ones); the rest give way.
    public static func frame(_ c: PresenceTimeline.Capsule, at now: Double, reducedMotion reduced: Bool, maxAvatars: Int = .max) -> Frame {
        var shown = 0
        var avatars: [Avatar] = []
        var x = avatarX, total = 0.0
        for v in c.viewers {
            let staying = stays(c, v)
            if staying && shown >= maxAvatars { continue }
            if staying { shown += 1 }
            let withCapsule = v.joined <= c.appeared
            var weight = withCapsule || reduced ? 1 : easeOut(clamp((now - v.joined) / join))
            var scale = 1.0
            var opacity = withCapsule ? 1 : clamp((now - v.joined) / (reduced ? reducedFade : popFade))
            if !withCapsule && !reduced { scale = 0.4 + 0.6 * easeOutBack(clamp((now - v.joined) / pop)) }
            if !staying, let left = v.left {
                let gone = now - left
                if gone >= (reduced ? reducedFade : leave) { continue }
                weight = min(weight, reduced ? 0 : 1 - easeInOut(clamp(gone / leave)))
                let fade = clamp(gone / (reduced ? reducedFade : leaveFade))
                opacity = min(opacity, 1 - fade)
                if !reduced { scale = min(scale, 1 - 0.5 * easeIn(fade)) }
            }
            avatars.append(Avatar(user: v.user, x: x, scale: scale, opacity: opacity))
            x += step * weight
            total += weight
        }
        let width = eyesOnly + firstAvatar * min(total, 1) + step * max(total - 1, 0)
        var scale = reduced ? 1 : 0.6 + 0.4 * easeOutBack(clamp((now - c.appeared) / appear))
        var opacity = clamp((now - c.appeared) / (reduced ? reducedFade : appearFade))
        if let vanished = c.vanished {
            let q = clamp((now - vanished) / (reduced ? reducedFade : vanish))
            if !reduced { scale = min(scale, 1 - 0.4 * easeIn(q)) }
            opacity = min(opacity, 1 - q)
        }
        let (open, gaze) = eyes(c, at: now, reduced: reduced)
        let eyes = eyeCenters.map { cx in
            Eye(cx: cx, cy: eyeY, whiteWidth: whiteWidth, whiteHeight: mix(closedHeight, whiteHeight, open),
                whiteOpacity: smoothstep(0, 0.3, open), pupilX: cx + gaze * open,
                pupilWidth: mix(closedWidth, pupilWidth, open), pupilHeight: mix(closedHeight, pupilHeight, open))
        }
        return Frame(width: width, scale: scale, opacity: opacity, eyes: eyes, avatars: avatars)
    }

    static func clamp(_ x: Double) -> Double { min(max(x, 0), 1) }
    static func mix(_ a: Double, _ b: Double, _ t: Double) -> Double { a + (b - a) * t }
    static func easeOut(_ t: Double) -> Double { 1 - pow(1 - t, 3) }
    static func easeIn(_ t: Double) -> Double { t * t * t }
    static func easeInOut(_ t: Double) -> Double { t < 0.5 ? 4 * t * t * t : 1 - pow(-2 * t + 2, 3) / 2 }
    /// A small overshoot: the avatars' spring.
    static func easeOutBack(_ t: Double) -> Double { 1 + 2.2 * pow(t - 1, 3) + 1.2 * pow(t - 1, 2) }
    static func smoothstep(_ a: Double, _ b: Double, _ x: Double) -> Double {
        let t = clamp((x - a) / (b - a))
        return t * t * (3 - 2 * t)
    }
}
