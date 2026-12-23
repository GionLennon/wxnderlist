import XCTest
@testable import Wxnderlist

/// The comment keyboard coming up keeps the writing that was in view above the field, without
/// scrolling for the room below it (an empty page slid under the pinned title, Dec 23). The
/// numbers are an iPhone's as measured: with the keyboard up the scroll view shows 422 (it was
/// 750) and has a 328 bottom inset.
@MainActor final class KeyboardInsetTests: XCTestCase {
    func before(_ offset: CGFloat, content: CGFloat) -> KeyboardInset {
        KeyboardInset(bottom: 0, offset: offset, content: content, visible: 422)
    }
    func after(_ offset: CGFloat, content: CGFloat) -> KeyboardInset {
        KeyboardInset(bottom: 328, offset: offset, content: content, visible: 422)
    }

    func testAnEmptyPageDoesntSlideUnderTheTitle() {
        // The page's writing ends at 225, well inside the 422 that shows.
        XCTAssertNil(KeyboardInset.scroll(from: before(0, content: 546), to: after(0, content: 546), writingEnds: 225))
    }

    func testOnlyAsMuchAsTheKeyboardCoversOfTheWriting() {
        // Writing to 600: 178 of it is below what shows.
        XCTAssertEqual(KeyboardInset.scroll(from: before(0, content: 1200), to: after(0, content: 1200), writingEnds: 600), 178)
    }

    func testAThreadMovesUpByTheKeyboard() {
        XCTAssertEqual(KeyboardInset.scroll(from: before(100, content: 3000), to: after(100, content: 3000)), 428)
    }

    func testNearItsEndItStopsAtTheEnd() {
        // 400 of content, 94 seen above the inset: its end is 306 down, short of the keyboard's 328.
        XCTAssertEqual(KeyboardInset.scroll(from: before(0, content: 400), to: after(0, content: 400)), 306)
    }

    func testAlreadyAtTheEndStays() {
        XCTAssertNil(KeyboardInset.scroll(from: before(460, content: 546), to: after(460, content: 546)))
    }

    func testTheKeyboardGoingDoesNothing() {
        XCTAssertNil(KeyboardInset.scroll(from: after(400, content: 3000), to: before(400, content: 3000)))
    }
}
