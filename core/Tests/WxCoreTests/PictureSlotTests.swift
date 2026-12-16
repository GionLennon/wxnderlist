import Foundation
import Testing
@testable import WxCore

@Suite struct PictureSlotTests {
    @Test func aPictureLoadsOnceAndStays() {
        var slot = PictureSlot()
        let first = slot.show("noel")
        #expect(first)
        let drawn = slot.didLoad("noel")
        #expect(drawn)
        let again = slot.show("noel")
        #expect(again == false)
        #expect(slot.loaded)
    }

    @Test func someoneWithoutAPictureAndBackLoadsItAgain() {
        // A reused row: Noel, then an agent with no picture, then Noel again.
        var slot = PictureSlot()
        _ = slot.show("noel")
        _ = slot.didLoad("noel")
        let agent = slot.show(nil)
        #expect(agent == false)
        #expect(slot.loaded == false)  // the initials, not Noel's picture
        let back = slot.show("noel")
        #expect(back)  // loaded again (it drew initials for good)
    }

    @Test func aLatePictureForSomeoneElseIsNotDrawn() {
        var slot = PictureSlot()
        _ = slot.show("juno")
        _ = slot.show("noel")
        let late = slot.didLoad("juno")
        #expect(late == false)
        #expect(slot.loaded == false)
        let mine = slot.didLoad("noel")
        #expect(mine)
    }

    @Test func aFailedLoadIsAskedAgain() {
        var slot = PictureSlot()
        _ = slot.show("noel")
        // Nothing loaded (offline): the next change asks again.
        let again = slot.show("noel")
        #expect(again)
    }

    @Test func aPictureThatDidNotComeIsAskedForOnceSyncWorks() {
        var slot = PictureSlot()
        #expect(!slot.asksAgain(after: .idle(Date())))  // nobody's picture
        _ = slot.show("noel")
        #expect(!slot.asksAgain(after: .offline("No connection")))
        #expect(!slot.asksAgain(after: .syncing))
        #expect(slot.asksAgain(after: .idle(Date())))
        _ = slot.didLoad("noel")
        #expect(!slot.asksAgain(after: .idle(Date())))
    }
}
