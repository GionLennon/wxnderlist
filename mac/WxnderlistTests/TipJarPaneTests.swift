import Foundation
import Testing
@testable import Wxnderlist

/// The Mac app from the website never shows the tip jar: only an app from the App Store can take tips.
@Suite struct TipJarPaneTests {
    func app(receipt: Bool) throws -> Bundle {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("TipJarPaneTests-\(UUID().uuidString)/Wxnderlist.app")
        let contents = root.appendingPathComponent("Contents")
        try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
        let info: [String: Any] = ["CFBundleIdentifier": "com.example.wxnderlist", "CFBundlePackageType": "APPL"]
        try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0).write(to: contents.appendingPathComponent("Info.plist"))
        if receipt {
            let dir = contents.appendingPathComponent("_MASReceipt")
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try Data([1]).write(to: dir.appendingPathComponent("receipt"))
        }
        return try #require(Bundle(url: root))
    }

    @Test func theAppFromTheWebsiteHasNoTipJar() throws {
        #expect(!SettingsWindowController.fromAppStore(try app(receipt: false)))
    }

    @Test func anAppFromTheAppStoreMayHaveIt() throws {
        #expect(SettingsWindowController.fromAppStore(try app(receipt: true)))
    }

    @Test func thisBuildHasNone() {
        #expect(!SettingsWindowController.fromAppStore())
    }
}
