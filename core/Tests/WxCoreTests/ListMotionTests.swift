import Testing
@testable import WxCore

struct ScrollClampTests {
    // 60 rows of 46 (2760 tall) in a view 700 tall, 40 of room under the last row.
    @Test func withinTheContentStaysWhereItIs() {
        #expect(ScrollClamp.top(0, contentHeight: 2760, viewHeight: 700, insetBottom: 40) == nil)
        #expect(ScrollClamp.top(1000, contentHeight: 2760, viewHeight: 700, insetBottom: 40) == nil)
        // At its end exactly.
        #expect(ScrollClamp.top(2100, contentHeight: 2760, viewHeight: 700, insetBottom: 40) == nil)
    }

    @Test func aListThatGotShorterAtItsEndScrollsUpWithIt() {
        // Scrolled to the end, then a row (46) went away: its end meets the view's bottom again.
        #expect(ScrollClamp.top(2100, contentHeight: 2714, viewHeight: 700, insetBottom: 40) == 2054)
        // Two rows went away while it was a row from the end: up by one.
        #expect(ScrollClamp.top(2054, contentHeight: 2668, viewHeight: 700, insetBottom: 40) == 2008)
    }

    @Test func aListShorterThanTheViewShowsFromItsStart() {
        #expect(ScrollClamp.top(300, contentHeight: 400, viewHeight: 700) == 0)
        // Under a title bar 52 tall, its start is just under it.
        #expect(ScrollClamp.top(300, contentHeight: 400, viewHeight: 700, insetTop: 52) == -52)
        #expect(ScrollClamp.top(-52, contentHeight: 400, viewHeight: 700, insetTop: 52) == nil)
    }

    @Test func neverAboveItsStart() {
        #expect(ScrollClamp.top(-100, contentHeight: 2760, viewHeight: 700, insetTop: 52) == -52)
    }
}

struct RowMotionTests {
    @Test func changesInViewOrBelowItSlide() {
        // Not scrolled: anything slides.
        #expect(RowMotion.slides(removals: [0], insertions: [], firstInView: 0))
        #expect(RowMotion.slides(removals: [12], insertions: [40], firstInView: 0))
        // Scrolled to row 31: a row there or below it going, or coming below the first in view.
        #expect(RowMotion.slides(removals: [31], insertions: [], firstInView: 31))
        #expect(RowMotion.slides(removals: [38], insertions: [44], firstInView: 31))
        #expect(RowMotion.slides(removals: [], insertions: [], firstInView: 31))
    }

    @Test func aChangeAboveTheFirstRowInViewHappensAtOnce() {
        // Dragged from the bottom up out of view: put in above the rows in view.
        #expect(!RowMotion.slides(removals: [40], insertions: [30], firstInView: 31))
        // Taken out above the rows in view (another device's move, say).
        #expect(!RowMotion.slides(removals: [5], insertions: [], firstInView: 31))
        #expect(!RowMotion.slides(removals: [], insertions: [0], firstInView: 1))
    }
}
