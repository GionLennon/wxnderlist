import Foundation
import Testing
@testable import WxCore

/// How much is on a page, as its item's mark shows it (fixtures/page_preview.json).
struct PagePreviewTests {
    struct Fixture: Decodable {
        struct Case: Decodable { let name: String; let text: String; let title: String; let length: Int; let lines: [[Int]?] }
        let cases: [Case]
    }

    @Test func theFixtureCasesFillTheirLines() throws {
        for c in try Fixtures.load("page_preview.json", as: Fixture.self).cases {
            #expect(PagePreview.length(c.text, title: c.title) == c.length, "\(c.name)")
            #expect(PagePreview.lines(c.text, title: c.title) == c.lines.map { $0.map { PagePreview.Bar($0[0], $0[1]) } }, "\(c.name)")
        }
    }

    @Test func noPageHasTheTitlesLineAlone() {
        #expect(PagePreview.lines(nil, title: "Anything") == [PagePreview.Bar(0, 18), nil, nil, nil])
    }

    @Test func moreTextNeverEmptiesALine() {
        var last = [0, 0, 0, 0]
        for n in stride(from: 0, through: 700, by: 7) {
            let widths = PagePreview.lines(String(repeating: "x", count: n), title: "").map { $0?.width ?? 0 }
            #expect(zip(widths, last).allSatisfy { $0 >= $1 }, "\(n)")
            #expect(zip(widths, PagePreview.widths).allSatisfy { $0 <= $1 }, "\(n)")
            last = widths
        }
    }
}
