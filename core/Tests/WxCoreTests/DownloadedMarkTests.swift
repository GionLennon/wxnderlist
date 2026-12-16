#if os(macOS)
import Foundation
import Testing
@testable import WxCore

/// Files people attach carry macOS's "downloaded from the internet" mark, so it checks them
/// before they open.
struct DownloadedMarkTests {
    @Test func anAttachedFileIsMarked() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("wx-mark-\(UUID().uuidString).command")
        try Data("echo hello".utf8).write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        func mark() throws -> [String: Any]? { try URL(fileURLWithPath: file.path).resourceValues(forKeys: [.quarantinePropertiesKey]).quarantineProperties }
        #expect(try mark() == nil)
        FileCache.markDownloaded(file)
        #expect(try mark()?[kLSQuarantineAgentNameKey as String] as? String == "Wxnderlist")
    }
}
#endif
