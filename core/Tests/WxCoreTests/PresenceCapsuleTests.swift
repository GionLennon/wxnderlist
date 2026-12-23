import XCTest
@testable import WxCore

/// fixtures/presence-capsule.json: the timeline kept as people come and go, and the capsule
/// drawn from it (the web's Wx.PresenceTimeline and presence_capsule.js pass the same cases).
final class PresenceCapsuleTests: XCTestCase {
    struct Person: Decodable { let user: String; let open: String? }
    struct Step: Decodable {
        let t: Double
        let list: String?
        let people: [Person]?
        let prune: Bool?
        let capsules: [String: PresenceTimeline.Capsule]
        let next_prune: Double?
    }
    struct TimelineCase: Decodable { let name: String; let steps: [Step] }
    struct Eye: Decodable { let cx, cy, whiteWidth, whiteHeight, whiteOpacity, pupilX, pupilWidth, pupilHeight: Double }
    struct Avatar: Decodable { let user: String; let x, scale, opacity: Double }
    struct Frame: Decodable { let width, scale, opacity: Double; let eyes: [Eye]; let avatars: [Avatar] }
    struct Sample: Decodable { let capsule: String; let t: Double; let reduced: Bool; let max: Int?; let frame: Frame }
    struct Settle: Decodable { let capsule: String; let reduced: Bool; let at: Double }
    struct Fit: Decodable { let n: Int; let room: Double; let avatars: Int }
    struct Label: Decodable { let names: [String]; let label: String }
    struct Geometry: Decodable { let height, eyes_only, avatar_x, avatar_side, step, first_avatar, separator: Double }
    struct Fixture: Decodable {
        let geometry: Geometry
        let timeline: [TimelineCase]
        let capsules: [String: PresenceTimeline.Capsule]
        let frames: [Sample]
        let settles: [Settle]
        let fit: [Fit]
        let labels: [Label]
    }

    func fixture() throws -> Fixture { try Fixtures.load("presence-capsule.json", as: Fixture.self) }

    func testTheGeometryIsTheDesigns() throws {
        let g = try fixture().geometry
        XCTAssertEqual(PresenceCapsule.height, g.height)
        XCTAssertEqual(PresenceCapsule.eyesOnly, g.eyes_only)
        XCTAssertEqual(PresenceCapsule.avatarX, g.avatar_x)
        XCTAssertEqual(PresenceCapsule.avatarSide, g.avatar_side)
        XCTAssertEqual(PresenceCapsule.step, g.step)
        XCTAssertEqual(PresenceCapsule.firstAvatar, g.first_avatar)
        XCTAssertEqual(PresenceCapsule.separator, g.separator)
        XCTAssertEqual(PresenceCapsule.width(avatars: 1), 41)  // the design's first frame
        XCTAssertEqual(PresenceCapsule.width(avatars: 2), 54)  // and its second
    }

    func testTheTimeline() throws {
        for c in try fixture().timeline {
            var timeline = PresenceTimeline()
            for step in c.steps {
                if step.prune == true {
                    timeline = timeline.pruned(at: step.t)
                } else {
                    timeline = timeline.updated(people: (step.people ?? []).map { ($0.user, $0.open) }, listID: step.list, at: step.t)
                }
                XCTAssertEqual(timeline.capsules, step.capsules, "\(c.name) at \(step.t)")
                XCTAssertEqual(timeline.nextPrune, step.next_prune, "\(c.name) at \(step.t): next prune")
            }
        }
    }

    func testTheFrames() throws {
        let f = try fixture()
        for s in f.frames {
            let got = PresenceCapsule.frame(f.capsules[s.capsule]!, at: s.t, reducedMotion: s.reduced, maxAvatars: s.max ?? .max)
            let what = "\(s.capsule) at \(s.t)\(s.reduced ? ", reduced" : "")"
            for (a, b, name) in [(got.width, s.frame.width, "width"), (got.scale, s.frame.scale, "scale"), (got.opacity, s.frame.opacity, "opacity")] {
                XCTAssertEqual(a, b, accuracy: 0.0001, "\(what): \(name)")
            }
            XCTAssertEqual(got.eyes.count, s.frame.eyes.count, what)
            for (g, w) in zip(got.eyes, s.frame.eyes) {
                for (a, b, name) in [(g.cx, w.cx, "cx"), (g.cy, w.cy, "cy"), (g.whiteWidth, w.whiteWidth, "whiteWidth"), (g.whiteHeight, w.whiteHeight, "whiteHeight"),
                                     (g.whiteOpacity, w.whiteOpacity, "whiteOpacity"), (g.pupilX, w.pupilX, "pupilX"), (g.pupilWidth, w.pupilWidth, "pupilWidth"), (g.pupilHeight, w.pupilHeight, "pupilHeight")] {
                    XCTAssertEqual(a, b, accuracy: 0.0001, "\(what): eye \(name)")
                }
            }
            XCTAssertEqual(got.avatars.map(\.user), s.frame.avatars.map(\.user), what)
            for (g, w) in zip(got.avatars, s.frame.avatars) {
                for (a, b, name) in [(g.x, w.x, "x"), (g.scale, w.scale, "scale"), (g.opacity, w.opacity, "opacity")] {
                    XCTAssertEqual(a, b, accuracy: 0.0001, "\(what): \(g.user)'s \(name)")
                }
            }
        }
        for s in f.settles {
            XCTAssertEqual(PresenceCapsule.settlesAt(f.capsules[s.capsule]!, reducedMotion: s.reduced), s.at, accuracy: 0.000001, "\(s.capsule) settles")
        }
    }

    /// The design's four frames: reading looks at the title, the glance at the avatars, the blink is two lines.
    func testTheDesignsFrames() throws {
        let c = try fixture().capsules["second"]!
        let reading = PresenceCapsule.frame(c, at: 104, reducedMotion: false)
        XCTAssertEqual(reading.eyes[0].pupilX, 6.925, accuracy: 0.0001)
        XCTAssertEqual(reading.width, 41)
        let glance = PresenceCapsule.frame(c, at: 105.18, reducedMotion: false)
        XCTAssertEqual(glance.eyes[0].pupilX, 8.675, accuracy: 0.0001)
        XCTAssertEqual(glance.eyes[1].pupilX, 16.425, accuracy: 0.0001)
        let blink = PresenceCapsule.frame(c, at: 105.4, reducedMotion: false)
        XCTAssertEqual(blink.eyes[0].pupilWidth, 6)
        XCTAssertEqual(blink.eyes[0].pupilHeight, 1.5)
        XCTAssertEqual(blink.eyes[0].whiteOpacity, 0)
        let back = PresenceCapsule.frame(c, at: 105.54, reducedMotion: false)
        XCTAssertEqual(back.eyes[0].pupilX, 6.925, accuracy: 0.0001)
        XCTAssertEqual(back.width, 54)
        XCTAssertEqual(back.avatars.map(\.x), [22, 35])
    }

    /// One viewer arriving gets the same look once the capsule is in (design feedback, Dec 22);
    /// people already there when the list opened get none, and Reduce Motion only fades.
    func testOneViewerGetsALook() throws {
        let f = try fixture()
        let one = f.capsules["arriving"]!
        func eye(_ t: Double, reduced: Bool = false) -> PresenceCapsule.Eye { PresenceCapsule.frame(one, at: t, reducedMotion: reduced).eyes[0] }
        XCTAssertEqual(eye(100.28).pupilX, 6.925, accuracy: 0.0001)    // in, reading
        XCTAssertEqual(eye(100.46).pupilX, 8.675, accuracy: 0.0001)    // glanced at the avatar
        XCTAssertEqual(eye(100.7).whiteOpacity, 0)                     // shut
        XCTAssertEqual(eye(100.7).pupilHeight, 1.5)
        XCTAssertEqual(eye(100.82).pupilX, 6.925, accuracy: 0.0001)    // back to reading
        XCTAssertEqual(eye(100.82).whiteHeight, 10.5)
        XCTAssertEqual(PresenceCapsule.settlesAt(one, reducedMotion: false), 100.82, accuracy: 0.000001)
        XCTAssertEqual(eye(100.46, reduced: true).pupilX, 6.925, accuracy: 0.0001)
        XCTAssertEqual(PresenceCapsule.settlesAt(one, reducedMotion: true), 100.15, accuracy: 0.000001)

        let already = f.capsules["already"]!
        for t in [0.3, 0.46, 0.7] {
            XCTAssertEqual(PresenceCapsule.frame(already, at: t, reducedMotion: false).eyes[0].pupilX, 6.925, accuracy: 0.0001, "already there at \(t)")
        }
        XCTAssertEqual(PresenceCapsule.settlesAt(already, reducedMotion: false), 0.28, accuracy: 0.000001)

        // A second viewer during the first look: the pupils go on from the glance (no jump back to the title).
        let both = f.capsules["overlapping"]!
        let before = PresenceCapsule.frame(both, at: 100.4999, reducedMotion: false).eyes[0].pupilX
        let after = PresenceCapsule.frame(both, at: 100.5001, reducedMotion: false).eyes[0].pupilX
        XCTAssertEqual(before, after, accuracy: 0.01)
        XCTAssertEqual(PresenceCapsule.settlesAt(both, reducedMotion: false), 101.04, accuracy: 0.000001)
    }

    /// Every colour is a theme variable, and in all eight themes, light and dark, the eyes read as
    /// eyes: light whites, dark pupils (4.5:1 between them), whites apart from the capsule, and a
    /// shut eye's line standing out from the capsule (3:1, WCAG's for what isn't text).
    func testTheColoursAreTheThemesInEveryTheme() {
        XCTAssertEqual(Theme.all.count, 8)
        for theme in Theme.all {
            for dark in [false, true] {
                let c = theme.set(dark: dark).colors
                let p = PresenceCapsule.colors(c)
                let what = "\(theme.name) \(dark ? "dark" : "light")"
                let variables = [c.fillBase, c.bgRaised, c.fgPrimary]
                for colour in [p.capsule, p.white, p.pupil, p.line] { XCTAssertTrue(variables.contains(colour), what) }
                XCTAssertEqual(p.capsule, c.fillBase, "\(what): the checkbox's colour")
                let contrast = ColorSystem.M.contrast
                XCTAssertGreaterThan(ColorSystem.M.lum(p.white, threshold: 0.04045), ColorSystem.M.lum(p.pupil, threshold: 0.04045), "\(what): light whites, dark pupils")
                XCTAssertGreaterThanOrEqual(contrast(p.white, p.pupil), 4.5, "\(what): pupils on whites")
                XCTAssertGreaterThanOrEqual(contrast(p.line, p.capsule), 3, "\(what): a shut eye on the capsule")
                XCTAssertGreaterThanOrEqual(contrast(p.white, p.capsule), 1.1, "\(what): whites on the capsule")
                XCTAssertEqual(PresenceCapsule.pupil(p, open: 1), p.pupil)
                XCTAssertEqual(PresenceCapsule.pupil(p, open: 0).uppercased(), p.line.uppercased())
            }
        }
    }

    func testFitAndLabels() throws {
        let f = try fixture()
        for c in f.fit { XCTAssertEqual(PresenceCapsule.avatarsFitting(c.n, room: c.room), c.avatars, "\(c.n) in \(c.room)") }
        for c in f.labels { XCTAssertEqual(PresenceCapsule.label(names: c.names), c.label) }
    }

    /// Presence in full becomes one step per avatar count (all of them first); its icon is the eyes alone.
    func testStepsCollapseTheAvatarsBeforeTheEyes() {
        let steps = RowMeta.steps([.here, .comments], unreadComments: false)
        let expanded = PresenceCapsule.steps(steps, viewers: 3)
        XCTAssertEqual(expanded.map(\.avatars), [3, 2, 1, 0, 0, 0, 0])
        XCTAssertEqual(expanded.map { $0.forms[.here] }, [.full, .full, .full, .icon, .icon, .hidden, .hidden])
        XCTAssertEqual(PresenceCapsule.steps(RowMeta.steps([.comments], unreadComments: false), viewers: 0).map(\.avatars), [0, 0, 0])
    }

    /// Someone opening a to-do a while after you opened the list arrives (animated), even when
    /// nobody was there before them; told only when people change, they'd be taken as already there.
    func testTheFirstToComeArrivesWhenTheListWasOpenedAlone() {
        let ann = [(user: "ann", open: Optional("milk"))]
        let told = PresenceTimeline().opened(listID: "trip", at: 100).updated(people: ann, listID: "trip", at: 106)
        XCTAssertEqual(told.capsules["milk"]?.appeared, 106)
        XCTAssertGreaterThan(PresenceCapsule.settlesAt(told.capsules["milk"]!, reducedMotion: false), 106)
        let untold = PresenceTimeline().updated(people: ann, listID: "trip", at: 106)
        XCTAssertEqual(untold.capsules["milk"]?.appeared, PresenceTimeline.longAgo)
        // Opening the same list again changes nothing.
        XCTAssertEqual(told.opened(listID: "trip", at: 107), told)
    }
}
