import Foundation
import Testing
@testable import WxCore

/// A page item's mark showing what's on its page (fixtures/page_preview.json).
struct PagePreviewTests {
    struct Fixture: Decodable {
        struct Line: Decodable { let bars: [[Int]]; let dim: Bool? }
        struct Case: Decodable { let name: String; let text: String; let title: String; let lines: [Line] }
        let cases: [Case]
    }

    @Test func theFixtureCasesDrawTheirBars() throws {
        for c in try Fixtures.load("page_preview.json", as: Fixture.self).cases {
            let expected = c.lines.map { PagePreview.Line($0.bars.map { PagePreview.Bar($0[0], $0[1]) }, dim: $0.dim ?? false) }
            #expect(PagePreview.lines(c.text, title: c.title) == expected, "\(c.name)")
        }
    }

    @Test func noPageHasTheTitlesBarAlone() {
        #expect(PagePreview.lines(nil, title: "Anything") == [PagePreview.Line([PagePreview.Bar(0, 4)])] + Array(repeating: PagePreview.Line([]), count: 3))
    }

    @Test func everyBarStaysOnItsLine() throws {
        let text = (1...8).map { "Line \($0) with some words of many different lengths in it" }.joined(separator: "\n")
        for (line, width) in zip(PagePreview.lines(text, title: ""), PagePreview.widths) {
            for bar in line.bars { #expect(bar.x >= 0 && bar.width >= 2 && bar.x + bar.width <= width) }
        }
    }
}
