import AppKit
import Testing
@testable import Wxnderlist

/// The All pill in a list with tags and kinds is a split button: a click on its words picks All,
/// one on the ▾ at its end opens the menu (All tags, All types).
@MainActor @Suite struct SplitPillTests {
    @Test func theWordsPickAllAndTheEndOpensTheMenu() {
        let width: CGFloat = 100
        #expect(SplitPillButton.part(at: 4, width: width) == .main)
        #expect(SplitPillButton.part(at: width - SplitPillButton.menuWidth - 1, width: width) == .main)
        #expect(SplitPillButton.part(at: width - SplitPillButton.menuWidth, width: width) == .menu)
        #expect(SplitPillButton.part(at: width - 2, width: width) == .menu)
    }

    @Test func thePillMakesRoomForTheMenuBesideItsWords() {
        let pill = SplitPillButton()
        pill.attributedTitle = NSAttributedString(string: "All tags  25", attributes: [.font: NSFont.systemFont(ofSize: PillButton.fontSize, weight: .semibold)])
        let words = ceil(pill.attributedTitle.size().width)
        #expect(pill.intrinsicContentSize.width == words + 2 * PillButton.sidePadding + SplitPillButton.menuWidth)
        #expect(pill.intrinsicContentSize.height == PillButton.height)
    }
}
