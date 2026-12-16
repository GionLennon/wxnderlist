import AppKit
import Testing
@testable import Wxnderlist

/// View ▸ Edit Theme… is there only on a Mac where the theme editor is turned on.
@MainActor @Suite(.serialized) struct ThemeEditorMenuTests {
    private func hasItem(on: Bool) -> Bool {
        let before = UserDefaults.standard.object(forKey: "ThemeEditor")
        defer { UserDefaults.standard.set(before, forKey: "ThemeEditor") }
        UserDefaults.standard.set(on, forKey: "ThemeEditor")
        return MainMenu.build().items.contains { $0.submenu?.items.contains { $0.action == #selector(AppDelegate.editTheme(_:)) } ?? false }
    }

    @Test func offUnlessTurnedOn() {
        #expect(!hasItem(on: false))
        #expect(hasItem(on: true))
    }
}
