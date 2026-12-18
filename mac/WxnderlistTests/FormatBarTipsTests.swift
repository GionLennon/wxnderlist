import Testing
import WxCore
@testable import Wxnderlist

/// The format bar's tips: each mark's name with the ⌘ key the page really marks with.
@MainActor @Suite struct FormatBarTipsTests {
    @Test func marksShowTheirShortcuts() {
        #expect(PageFormatBar.tip(for: .bold) == "Bold · ⌘B")
        #expect(PageFormatBar.tip(for: .italic) == "Italic · ⌘I")
        #expect(PageFormatBar.tip(for: .underline) == "Underline · ⌘U")
    }

    @Test func codeHasNoShortcut() {
        #expect(PageFormatBar.tip(for: .code) == "Code")
    }

    @Test func noKeyNoShortcut() {
        #expect(PageFormatBar.tip("Paragraph Style", key: nil) == "Paragraph Style")
    }
}
