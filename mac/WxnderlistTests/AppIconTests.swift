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

    /// All the icons fit in Settings' width, none squeezed, from edge to edge.
    @Test func theIconsFitThePane() throws {
        let icons = Theme.all.map { AppIconButton(theme: $0) { _ in } }
        let row = AppIconRow.row(icons)
        row.widthAnchor.constraint(equalToConstant: SettingsWindowController.width).isActive = true
        row.layoutSubtreeIfNeeded()
        #expect(Set(icons.map(\.frame.width)) == [AppIconRow.iconSize + 12])
        #expect(icons.first?.frame.minX == 0)
        #expect(icons.last?.frame.maxX == SettingsWindowController.width)
    }
}
