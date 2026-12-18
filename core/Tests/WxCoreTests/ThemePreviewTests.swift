import Foundation
import Testing
@testable import WxCore

/// The theme cards' places are the fixture's, which the web's test reads too (theme_preview_test.exs).
@Suite struct ThemePreviewTests {
    struct Fixture: Decodable {
        let title_size, title_baseline, box_radius, row_radius, checkbox_radius, bar_radius, bar_opacity: Double
        let line_width, ring_width, name_gap, name_size, grid_gap: Double
        let line: [String: String]
        let mac, phone: ThemePreview
    }

    @Test func theCardsAreTheFixtures() throws {
        let f = try Fixtures.load("theme-preview.json", as: Fixture.self)
        #expect(ThemePreview.mac == f.mac)
        #expect(ThemePreview.phone == f.phone)
        #expect([ThemePreview.titleSize, ThemePreview.titleBaseline, ThemePreview.boxRadius, ThemePreview.rowRadius, ThemePreview.checkboxRadius, ThemePreview.barRadius, ThemePreview.barOpacity]
            == [f.title_size, f.title_baseline, f.box_radius, f.row_radius, f.checkbox_radius, f.bar_radius, f.bar_opacity])
        #expect([ThemePreview.lineWidth, ThemePreview.ringWidth, ThemePreview.nameGap, ThemePreview.nameSize, ThemePreview.gridGap]
            == [f.line_width, f.ring_width, f.name_gap, f.name_size, f.grid_gap])
        #expect(["light": ThemePreview.line(dark: false), "dark": ThemePreview.line(dark: true)] == f.line)
    }

    /// Everything is inside what holds it, on whole points, and the plain stars are centred under the ribbon.
    @Test(arguments: [ThemePreview.mac, .phone]) func theDrawingFits(_ p: ThemePreview) {
        func inside(_ a: ThemePreview.Box, _ b: ThemePreview.Box) -> Bool { a.x >= 0 && a.y >= 0 && a.x + a.width <= b.width && a.y + a.height <= b.height }
        for row in p.rows {
            #expect(inside(row, p.box))
            for part in [p.checkbox, p.ribbon, p.ribbonStar, p.star] + p.bars { #expect(inside(part, row)) }
        }
        #expect(p.title.y + p.title.height <= p.rows[0].y)
        #expect(p.box.height + ThemePreview.nameGap + ThemePreview.nameSize <= p.card.height)
        #expect(p.star.x + p.star.width / 2 == p.ribbon.x + p.ribbon.width / 2)
        for b in [p.card, p.box, p.title, p.checkbox, p.ribbon, p.ribbonStar, p.star] + p.rows + p.bars {
            for v in [b.x, b.y, b.width, b.height] { #expect(v == v.rounded()) }
        }
    }

    /// On an iPhone the cards are as far from their settings card's top as from its sides.
    @Test func theSameRoomAboveAsAtTheSides() {
        #expect(ThemePreview.phoneGridWidth == 326)
        for width in [343.0, 370, 408] { #expect(ThemePreview.phoneGridEdge(in: width) * 2 + ThemePreview.phoneGridWidth == width) }
        #expect(ThemePreview.phoneGridEdge(in: 300) == 0)
        #expect(ThemePreview.phoneGridEdge(in: 800) == 44)
    }
}
