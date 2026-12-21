import Foundation
import Testing
@testable import Wxnderlist

/// A file's Download: a copy in the folder, never over a file that's there.
@MainActor @Suite struct DownloadsTests {
    @Test(arguments: [("map.png", "map 2.png", "map 3.png"), ("notes", "notes 2", "notes 3"), ("a.tar.gz", "a.tar 2.gz", "a.tar 3.gz")])
    func keepsWhatIsThere(_ name: String, _ second: String, _ third: String) throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let folder = root.appendingPathComponent("Downloads")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent(name)
        try Data("mine".utf8).write(to: file)
        try Data("theirs".utf8).write(to: folder.appendingPathComponent(name))
        #expect(try Downloads.copy(file, into: folder).lastPathComponent == second)
        #expect(try Downloads.copy(file, into: folder).lastPathComponent == third)
        #expect(try String(contentsOf: folder.appendingPathComponent(name), encoding: .utf8) == "theirs")
        #expect(try String(contentsOf: folder.appendingPathComponent(second), encoding: .utf8) == "mine")
    }

    @Test func saysWhenItCannot() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try Data("mine".utf8).write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        #expect(throws: (any Error).self) { try Downloads.copy(file, into: URL(fileURLWithPath: "/nowhere/at/all")) }
    }
}
