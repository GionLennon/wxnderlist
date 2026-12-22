import AppKit
import Testing
import WxCore
@testable import Wxnderlist

/// The app icons built into the app: each theme's can be set in the Dock, and Settings has its picture.
@MainActor @Suite struct AppIconTests {
    @Test(arguments: Theme.all) func everyThemesIconIsInTheApp(_ theme: Theme) throws {
        #expect(NSImage(named: theme.appIconPicture) != nil)
        guard let name = theme.dockIconPicture else { return }
        let light = try #require(AppIcon.picture(name, dark: false)?.tiffRepresentation)
        let dark = try #require(AppIcon.picture(name, dark: true)?.tiffRepresentation)
        #expect(light != dark)
    }
}
