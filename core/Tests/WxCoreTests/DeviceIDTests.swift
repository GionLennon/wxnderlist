import Foundation
import Testing
@testable import WxCore

@Suite struct DeviceIDTests {
    struct Full: Error {}

    @Test func theSameOneEachTimeAlsoAfterSigningOut() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("wx-device-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("device-id")
        let id = try #require(DeviceID.kept(in: file))
        #expect(UUID(uuidString: id) != nil)
        #expect(DeviceID.kept(in: file) == id)

        try Data().write(to: folder.appendingPathComponent("account.json"))
        try FileManager.default.createDirectory(at: folder.appendingPathComponent("files"), withIntermediateDirectories: true)
        DeviceID.emptyFolder(keeping: file)
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path) == ["device-id"])
        #expect(DeviceID.kept(in: file) == id)
        // Another folder (a test build's, another app's) is another device.
        #expect(DeviceID.kept(in: folder.appendingPathComponent("other/device-id")) != id)
    }

    @Test func somethingElseInItsPlaceIsReplaced() {
        var kept = "not an id"
        let id = DeviceID.kept(read: { kept }, write: { kept = $0 })
        #expect(id == kept && UUID(uuidString: kept) != nil)
    }

    @Test func oneThatCantBeKeptIsntUsed() {
        #expect(DeviceID.kept(read: { nil }, write: { _ in throw Full() }) == nil)
    }
}
