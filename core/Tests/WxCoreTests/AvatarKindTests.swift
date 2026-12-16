import XCTest
@testable import WxCore

/// Which avatar someone gets (AvatarKind, Store.avatarUser), and an agent's face as the
/// bitmap a native menu item shows (AgentFaceImage): never round, never initials.
final class AvatarKindTests: XCTestCase {
    func store() throws -> Store {
        let store = try Store(path: nil)
        try store.write { db in
            try UserRecord(id: "ann", revision: 1, rootID: nil, name: "Ann Lee", email: "ann@x", kind: "person").insert(db)
            var claude = UserRecord(id: "claude", revision: 1, rootID: nil, name: "Claude for Wx", email: "c@agents", kind: "agent", ownerID: "ann")
            claude.agentColor = "teal"
            try claude.insert(db)
        }
        return store
    }

    func testAnAgentIsItsHexagonAndAPersonIsRound() throws {
        let store = try store()
        XCTAssertEqual(AvatarKind.of(store.avatarUser("claude")), .agent(.teal), "the agent in the Assign menu, not its initials in a circle")
        XCTAssertEqual(AvatarKind.of(store.avatarUser("ann")), .person(name: "Ann Lee"))
        XCTAssertEqual(AvatarKind.of(store.avatarUser(nil)), .person(name: "?"))
        XCTAssertEqual(AvatarKind.of(nil, fallbackName: "Sam"), .person(name: "Sam"))
    }

    func testYourOwnAgentNotSyncedYetIsStillAnAgent() throws {
        let store = try store()
        var mine = UserRecord(id: "bob-claude", revision: 1, rootID: nil, name: "Claude", email: "j@agents", kind: "agent", ownerID: "bob")
        mine.agentColor = "blue"
        // The Assign menus offer your agents before they're on the list (assigning adds them).
        XCTAssertEqual(AvatarKind.of(store.avatarUser("bob-claude", ownAgents: [mine])), .agent(.blue))
        XCTAssertNil(store.avatarUser("bob-claude"), "unknown without the agents list")
        // The store's row wins over the last fetched list (its colour may have changed since).
        var stale = UserRecord(id: "claude", revision: 1, rootID: nil, name: "Claude for Wx", email: "c@agents", kind: "agent", ownerID: "ann")
        stale.agentColor = "pink"
        XCTAssertEqual(AvatarKind.of(store.avatarUser("claude", ownAgents: [stale])), .agent(.teal))
    }

    #if canImport(CoreGraphics)
    /// The pixel at (x, y) from the top-left, as RGBA 0...255.
    func pixel(_ image: CGImage, _ x: Int, _ y: Int) -> [Int] {
        var data = [UInt8](repeating: 0, count: image.width * image.height * 4)
        let context = CGContext(data: &data, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        let i = (y * image.width + x) * 4
        return data[i..<i + 4].map(Int.init)
    }

    func rgb(_ hex: String) -> [Int] {
        let c = AgentColor.rgb(hex)
        return [c.r, c.g, c.b].map { Int(($0 * 255).rounded()) } + [255]
    }

    func assertClose(_ got: [Int], _ want: [Int], _ message: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(zip(got, want).allSatisfy { abs($0 - $1) <= 2 }, "\(message): \(got) ≠ \(want)", file: file, line: line)
    }

    func testTheMenuImageIsAHexagonWithStillEyes() throws {
        // 24 points at 3× (an iPhone's menu item): 72 pixels, 3.6 a grid unit.
        let image = try XCTUnwrap(AgentFaceImage.cgImage(.teal, side: 24, scale: 3, dark: false))
        XCTAssertEqual(image.width, 72)
        XCTAssertEqual(image.height, 72)
        // Transparent where a circle would be filled: the corners and just inside the flat sides' edge.
        for (x, y) in [(1, 1), (70, 1), (1, 70), (70, 70), (2, 36), (69, 36)] {
            XCTAssertEqual(pixel(image, x, y)[3], 0, "transparent at \(x),\(y)")
        }
        // A circle of the same size would cover (12, 12); the hexagon's slanted edge doesn't.
        XCTAssertEqual(pixel(image, 12, 12)[3], 0, "a hexagon, not a circle")
        // The fill: the agent's colour, opaque, both above the eyes and below.
        assertClose(pixel(image, 36, 12), rgb(AgentColor.teal.hex(dark: false)), "the hexagon above the eyes")
        assertClose(pixel(image, 36, 60), rgb(AgentColor.teal.hex(dark: false)), "the hexagon below the eyes")
        // The still eyes: two upright strokes centred at (7.35, 9.55) and (12.65, 9.55) on the grid.
        assertClose(pixel(image, Int(7.35 * 3.6), Int(9.55 * 3.6)), rgb(AgentColor.eyesHex(dark: false)), "left eye")
        assertClose(pixel(image, Int(12.65 * 3.6), Int(9.55 * 3.6)), rgb(AgentColor.eyesHex(dark: false)), "right eye")
        // Between the eyes is the fill.
        assertClose(pixel(image, 36, Int(9.55 * 3.6)), rgb(AgentColor.teal.hex(dark: false)), "between the eyes")
    }

    func testDarkUsesTheDarkShadesAndAnyScale() throws {
        let image = try XCTUnwrap(AgentFaceImage.cgImage(.coral, side: 24, scale: 2, dark: true))
        XCTAssertEqual(image.width, 48)
        assertClose(pixel(image, 24, 8), rgb(AgentColor.coral.hex(dark: true)), "the dark shade")
        assertClose(pixel(image, Int(7.35 * 2.4), Int(9.55 * 2.4)), rgb(AgentColor.eyesHex(dark: true)), "dark eyes")
        let noEyes = try XCTUnwrap(AgentFaceImage.cgImage(.coral, side: 24, scale: 2, dark: true, eyes: false))
        assertClose(pixel(noEyes, Int(7.35 * 2.4), Int(9.55 * 2.4)), rgb(AgentColor.coral.hex(dark: true)), "without eyes")
    }
    #endif
}
