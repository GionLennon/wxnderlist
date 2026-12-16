import Foundation
import Testing
@testable import WxCore
@testable import wx

/// Names other people or the environment choose never point outside their folder.
@Suite struct SafeNamesTests {
    func file(_ name: String) -> FileRecord {
        FileRecord(id: "f1", revision: 1, taskID: "t1", listID: "l1", uploaderID: "bob", name: name, contentType: "text/plain", byteSize: 1, state: "ready")
    }

    @Test func anAttachedFilesNameStaysInTheFolder() {
        #expect(file("plan.pdf").safeName == "plan.pdf")
        for name in ["../../.zshrc", "/etc/hosts", "..", ".", "", "a/b.txt"] {
            let folder = URL(fileURLWithPath: "/tmp/here", isDirectory: true)
            let saved = folder.appendingPathComponent(file(name).safeName).standardizedFileURL
            #expect(saved.deletingLastPathComponent().path == folder.path, "\(name) → \(saved.path)")
        }
    }

    @Test func aProfileIsAlwaysAFolderOfItsOwn() throws {
        for bad in ["", "..", "../x", "a/b", ".hidden", "-p"] {
            #expect(throws: CLIError.self) { try Profile.check(bad) }
            #expect(throws: CLIError.self) { try Profile.load(bad) }
        }
        try Profile.check("laptop")
    }

    @Test func aServersAddressIsWholeOrSaysSo() throws {
        #expect(try address("https://wx.example.com").host == "wx.example.com")
        for bad in ["", "wx.example.com", "127.0.0.1:11434", "file:///etc/hosts", "not an address"] {
            #expect(throws: CLIError.self) { try address(bad) }
        }
    }
}
