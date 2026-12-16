import XCTest
import GRDB
@testable import WxCore

/// fixtures/agent-avatar.json: the hexagon, the colours, the fallback and the
/// eyes at sample times (the server and the web's JS pass the same cases).
final class AgentAvatarTests: XCTestCase {
    struct Eye: Decodable { let cx, cy, halfWidth, halfHeight, radius: Double }
    struct Sample: Decodable { let status: String; let t: Double; let eyes: [Eye] }
    struct Fallback: Decodable { let id, color: String }
    struct Next: Decodable { let used: [String]; let color: String }
    struct Label: Decodable { let agent: String; let owner: String?; let status: String?; let label: String }
    struct Phase: Decodable { let agent: String; let task: String?; let phase: Double }
    struct Fixture: Decodable {
        let hexagon: String
        let order: [String]
        let light, dark: [String: String]
        let fallback: [Fallback]
        let next: [Next]
        let labels: [Label]
        let still: [String: [Eye]]
        let loops: [String: Double]
        let samples: [Sample]
        let phases: [Phase]
    }

    func fixture() throws -> Fixture { try Fixtures.load("agent-avatar.json", as: Fixture.self) }

    func assertEyes(_ got: [AgentAvatar.Eye], _ want: [Eye], _ message: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(got.count, 2, message, file: file, line: line)
        for (g, w) in zip(got, want) {
            for (a, b, name) in [(g.cx, w.cx, "cx"), (g.cy, w.cy, "cy"), (g.halfWidth, w.halfWidth, "halfWidth"), (g.halfHeight, w.halfHeight, "halfHeight"), (g.radius, w.radius, "radius")] {
                XCTAssertEqual(a, b, accuracy: 0.0002, "\(message) \(name)", file: file, line: line)
            }
        }
    }

    func testTheHexagonAndColoursAreTheFixtures() throws {
        let f = try fixture()
        XCTAssertEqual(AgentAvatar.hexagonPath, f.hexagon)
        XCTAssertEqual(AgentColor.allCases.map(\.rawValue), f.order)
        for color in AgentColor.allCases {
            XCTAssertEqual(color.hex(dark: false), f.light[color.rawValue])
            XCTAssertEqual(color.hex(dark: true), f.dark[color.rawValue])
        }
        XCTAssertEqual(AgentColor.eyesHex(dark: false), f.light["eyes"])
        XCTAssertEqual(AgentColor.eyesHex(dark: true), f.dark["eyes"])
        XCTAssertEqual(AgentAvatar.queuedLoop, f.loops["queued"])
        XCTAssertEqual(AgentAvatar.workingLoop, f.loops["working"])
    }

    /// The absolute outline is the SVG path's: every point it reaches, in order.
    func testTheOutlineIsThePath() {
        guard case .move(18.66, 13) = AgentAvatar.hexagon.first, case .close = AgentAvatar.hexagon.last else { return XCTFail("starts and closes") }
        let ends = AgentAvatar.hexagon.compactMap { s -> [Double]? in
            switch s {
            case let .line(x, y), let .move(x, y): [x, y]
            case let .quad(_, _, x, y): [x, y]
            case .close: nil
            }
        }
        // Symmetric about x = 10 and y = 10, and inside the 20-unit grid.
        for e in ends {
            XCTAssert(ends.contains { abs($0[0] - (20 - e[0])) < 0.001 && abs($0[1] - e[1]) < 0.001 }, "mirrored in x: \(e)")
            XCTAssert(ends.contains { abs($0[0] - e[0]) < 0.001 && abs($0[1] - (20 - e[1])) < 0.001 }, "mirrored in y: \(e)")
            XCTAssert((0...20).contains(e[0]) && (0...20).contains(e[1]))
        }
    }

    func testAgentsWithoutAKeyGetOneFromTheirID() throws {
        for c in try fixture().fallback {
            XCTAssertEqual(AgentColor.of(key: nil, id: c.id).rawValue, c.color, c.id)
            XCTAssertEqual(AgentColor.of(key: "nonsense", id: c.id).rawValue, c.color, "an unknown key falls back too")
            XCTAssertEqual(AgentColor.of(key: "teal", id: c.id), .teal)
        }
    }

    func testANewAgentGetsTheLeastUsedColour() throws {
        for c in try fixture().next {
            XCTAssertEqual(AgentColor.next(used: c.used.compactMap(AgentColor.init(rawValue:))).rawValue, c.color, "\(c.used)")
        }
    }

    func testLabelsSayWhoseAgentAndWhatItsDoing() throws {
        for c in try fixture().labels {
            XCTAssertEqual(AgentAvatar.label(agent: c.agent, owner: c.owner, status: c.status.flatMap(AgentWorkStatus.init(rawValue:))), c.label)
        }
    }

    func testTheEyesAtSampleTimes() throws {
        for s in try fixture().samples {
            let status = AgentWorkStatus(rawValue: s.status)!
            assertEyes(AgentAvatar.eyes(status, t: s.t, reducedMotion: false), s.eyes, "\(s.status) at \(s.t)")
        }
    }

    func testReducedMotionAndNoStatusAreStill() throws {
        let f = try fixture()
        for t in [0, 1.515, 3.3] {
            assertEyes(AgentAvatar.eyes(.queued, t: t, reducedMotion: true), f.still["queued"]!, "queued, reduced")
            assertEyes(AgentAvatar.eyes(.working, t: t, reducedMotion: true), f.still["working"]!, "working, reduced")
            assertEyes(AgentAvatar.eyes(nil, t: t, reducedMotion: false), f.still["queued"]!, "no status")
        }
    }

    /// The eyes move only while the agent is at work on the to-do now (AgentWorkState's
    /// liveUntil): never while waiting, not once it's been quiet a while, never with reduced motion.
    func testEyesMoveOnlyWhileTheAgentIsAtWorkNow() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let later = now.addingTimeInterval(60)
        XCTAssertTrue(AgentAvatar.moves(.working, liveUntil: later, at: now, reducedMotion: false))
        XCTAssertFalse(AgentAvatar.moves(.working, liveUntil: later, at: later, reducedMotion: false), "its window is over")
        XCTAssertFalse(AgentAvatar.moves(.working, liveUntil: nil, at: now, reducedMotion: false), "claimed, nothing done: still")
        XCTAssertFalse(AgentAvatar.moves(.working, liveUntil: later, at: now, reducedMotion: true))
        XCTAssertFalse(AgentAvatar.moves(.queued, liveUntil: later, at: now, reducedMotion: false), "waiting: still")
        XCTAssertFalse(AgentAvatar.moves(nil, liveUntil: later, at: now, reducedMotion: false))
    }

    /// Queued blinks once a loop: shut (a flat capsule, 0.57 round) 2.135 s into it,
    /// 85 ms after it starts closing; open again 130 ms later; open the rest of the loop.
    func testQueuedBlinksOnceALoop() {
        func height(_ t: Double) -> Double { AgentAvatar.eyes(.queued, t: t, reducedMotion: false)[0].halfHeight }
        let shut = 2.135 - 0.62
        XCTAssertEqual(height(shut), 0.57, accuracy: 0.0001)
        XCTAssertEqual(AgentAvatar.eyes(.queued, t: shut, reducedMotion: false)[0].halfWidth, 0.62 + 0.57, accuracy: 0.0001)
        XCTAssertGreaterThan(height(2.05 - 0.62 - 0.001), 1.5, "open just before")
        XCTAssertGreaterThan(height(2.265 - 0.62 + 0.001), 1.5, "open again 130 ms after")
        let closed = stride(from: 0.0, to: 4.6, by: 0.005).filter { height($0) < 1 }
        XCTAssert(closed.allSatisfy { (2.05 - 0.62)...(2.265 - 0.62) ~= $0 }, "only one blink: \(closed)")
        // Gaze stays inside the reach Juno gave: 1.95 sideways.
        for t in stride(from: 0.0, to: 4.6, by: 0.05) {
            let eyes = AgentAvatar.eyes(.queued, t: t, reducedMotion: false)
            XCTAssertLessThanOrEqual(abs((eyes[0].cx + eyes[1].cx) / 2 - 10), 1.95 + 0.0001)
            XCTAssertEqual(eyes[1].cx - eyes[0].cx, 5.3, accuracy: 0.0001, "the eyes move together")
        }
    }

    /// Working: the dots trade places in 870 ms and hold for 510, mirrored about the centre.
    func testWorkingSwapsAndHolds() {
        let start = 1.38 - 0.49 // where its loop begins
        let a = AgentAvatar.eyes(.working, t: start, reducedMotion: false)
        XCTAssertEqual(a[0].cx, 7.35, accuracy: 0.0001)
        XCTAssertEqual(a[0].cy, 10, accuracy: 0.0001)
        let b = AgentAvatar.eyes(.working, t: start + 0.87, reducedMotion: false)
        XCTAssertEqual(b[0].cx, 12.65, accuracy: 0.0001, "swapped")
        let held = AgentAvatar.eyes(.working, t: start + 1.3, reducedMotion: false)
        XCTAssertEqual(held, b, "holding")
        for t in stride(from: 0.0, to: 1.38, by: 0.03) {
            let e = AgentAvatar.eyes(.working, t: t, reducedMotion: false)
            XCTAssertEqual(e[0].cx + e[1].cx, 20, accuracy: 0.0001)
            XCTAssertEqual(e[0].cy + e[1].cy, 20, accuracy: 0.0001)
            XCTAssertEqual(e[0].radius, 1.3)
        }
    }

    /// Each avatar has its own phase, from its agent and to-do: the fixture's, shared with the web.
    func testEachAvatarsPhaseIsTheFixtures() throws {
        for c in try fixture().phases {
            XCTAssertEqual(AgentAvatar.phase(agent: c.agent, task: c.task), c.phase, accuracy: 1e-9, "\(c.agent) on \(c.task ?? "nothing")")
        }
    }

    /// The phase moves the eyes that fraction of a loop on, in either status.
    func testThePhaseShiftsTheLoop() {
        for t in stride(from: 0.0, to: 5, by: 0.37) {
            XCTAssertEqual(AgentAvatar.eyes(.queued, t: t, reducedMotion: false, phase: 0.25), AgentAvatar.eyes(.queued, t: t + 0.25 * 4.6, reducedMotion: false))
            XCTAssertEqual(AgentAvatar.eyes(.working, t: t, reducedMotion: false, phase: 0.25), AgentAvatar.eyes(.working, t: t + 0.25 * 1.38, reducedMotion: false))
        }
        XCTAssertEqual(AgentAvatar.eyes(.queued, t: 1, reducedMotion: true, phase: 0.5), AgentAvatar.stillEyes(.queued), "still with reduced motion")
    }

    /// Two agents, or one agent on two to-dos, side by side: their eyes aren't in step,
    /// and their blinks don't line up (each shut at a different moment, never together).
    func testAvatarsSideBySideMoveAndBlinkOutOfStep() throws {
        let faces = try fixture().phases.map { AgentAvatar.phase(agent: $0.agent, task: $0.task) }
        XCTAssertEqual(Set(faces).count, faces.count, "every avatar its own phase")
        let a = AgentAvatar.phase(agent: "0193b2c4-1a2b-7c3d-8e4f-000000000001", task: "0193b2c4-1a2b-7c3d-8e4f-0000000000a1")
        let b = AgentAvatar.phase(agent: "0193b2c4-1a2b-7c3d-8e4f-000000000002", task: "0193b2c4-1a2b-7c3d-8e4f-0000000000a1")
        let c = AgentAvatar.phase(agent: "0193b2c4-1a2b-7c3d-8e4f-000000000001", task: "0193b2c4-1a2b-7c3d-8e4f-0000000000a2")
        XCTAssertNotEqual(a, b, "two agents on one to-do")
        XCTAssertNotEqual(a, c, "one agent on two to-dos")
        XCTAssertNotEqual(AgentAvatar.eyes(.working, t: 0.3, reducedMotion: false, phase: a), AgentAvatar.eyes(.working, t: 0.3, reducedMotion: false, phase: b))
        // Shut (half height under 1) at no moment for two of them at once, over several loops.
        for t in stride(from: 0.0, to: 4.6 * 3, by: 0.005) {
            let shut = faces.filter { AgentAvatar.eyes(.queued, t: t, reducedMotion: false, phase: $0)[0].halfHeight < 1 }
            XCTAssertLessThanOrEqual(shut.count, 1, "blinks line up at \(t)")
        }
        // The same avatar keeps its phase: computed again, it's the same (no jump on a redraw).
        XCTAssertEqual(AgentAvatar.phase(agent: "0193b2c4-1a2b-7c3d-8e4f-000000000001", task: "0193b2c4-1a2b-7c3d-8e4f-0000000000a1"), a)
    }

    func testRowsDrawAnAgentAssigneeAsItsFace() throws {
        let store = try Store(path: nil)
        try store.write { db in
            try UserRecord(id: "ann", revision: 1, rootID: nil, name: "Ann Lee", email: "ann@x", kind: "person").insert(db)
            var claude = UserRecord(id: "claude", revision: 1, rootID: nil, name: "Claude", email: "c@agents", kind: "agent", ownerID: "ann")
            claude.agentColor = "coral"
            try claude.insert(db)
        }
        XCTAssertEqual(store.agentFace(for: "claude", status: .working), AgentFace(color: .coral, status: .working, label: "Ann's Claude, working"))
        XCTAssertNil(store.agentFace(for: "ann"), "people stay round")
        XCTAssertNil(store.agentFace(for: nil))
    }
}

final class AgentAnnouncementsTests: XCTestCase {
    func testAStatusIsSaidOnceWhenItChanges() {
        var said = AgentAnnouncements()
        let queued = AgentFace(color: .violet, status: .queued, label: "Waiting for Ann's Claude")
        let working = AgentFace(color: .violet, status: .working, label: "Ann's Claude, working")
        XCTAssertNil(said.update(task: "t1", face: queued), "first drawn: nothing to say")
        XCTAssertNil(said.update(task: "t1", face: queued), "redrawn the same")
        XCTAssertEqual(said.update(task: "t1", face: working), "Ann's Claude, working")
        XCTAssertNil(said.update(task: "t1", face: working), "once")
        XCTAssertNil(said.update(task: "t2", face: working), "another to-do, first drawn")
        XCTAssertNil(said.update(task: "t1", face: nil), "handed back: the person's avatar, nothing said")
        XCTAssertEqual(said.update(task: "t1", face: queued), "Waiting for Ann's Claude", "assigned again")
    }
}
