import AppKit
import Testing
@testable import Wxnderlist

/// Invite People's To: field is measured on a cell of its own, never the field being typed in
/// (measuring that one restarts its editing and hangs the app).
@MainActor
struct TokenFieldMeasureTests {
    let font = NSFont.systemFont(ofSize: NSFont.systemFontSize)

    @Test func emptyAndOneTokenAreOneLine() {
        #expect(TokenField.height(of: [], width: 300, font: font) == 22)
        #expect(TokenField.height(of: ["ann@example.com"], width: 300, font: font) < 30)
    }

    @Test func manyTokensWrapToMoreLines() {
        let one = TokenField.height(of: ["Eve Park"], width: 200, font: font)
        let many = TokenField.height(of: (1...8).map { "person\($0)@example.com" }, width: 200, font: font)
        #expect(many > one * 2)
    }
}
