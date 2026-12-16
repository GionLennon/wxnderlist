import Foundation
import Testing
@testable import Wxnderlist

/// Which addresses written by people open on a click.
@Suite struct WrittenLinkTests {
    @Test(arguments: ["https://example.com/a", "http://nas.local:4000", "mailto:ann@example.com", "message://%3Cid@example.com%3E",
                      "tel:+4930123456", "things:///show?id=1", "wx://task/1"])
    func opens(_ address: String) throws {
        #expect(WrittenLink.canOpen(try #require(URL(string: address))))
    }

    @Test(arguments: ["file:///System/Applications/Calculator.app", "FILE:///System/Applications/Calculator.app", "file://localhost/tmp/a.command",
                      "file:/tmp/a.command", "file:///.file/id=1.2", "/System/Applications/Calculator.app", "Calculator.app",
                      "smb://files.example.com/share", "AFP://files.example.com", "nfs://files.example.com/a", "ftp://files.example.com"])
    func neverOpensAFile(_ address: String) throws {
        #expect(!WrittenLink.canOpen(try #require(URL(string: address))))
    }
}

/// The account's file, which holds its token.
@Suite struct PrivateFileTests {
    @Test func onlyThisUserCanReadIt() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("wx-private-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("account.json")
        // Over a file others could read, as an older version left it.
        try Data("old".utf8).write(to: file)
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: file.path)
        try PrivateFile.write(Data("new".utf8), to: file)
        #expect(try String(contentsOf: file, encoding: .utf8) == "new")
        #expect(try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? Int == 0o600)
        // Nothing else is left in the folder.
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path) == ["account.json"])
    }
}
