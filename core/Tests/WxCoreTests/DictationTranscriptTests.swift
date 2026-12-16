import Testing
@testable import WxCore

/// The mic's text: revisions replace, a new transcript after a pause is added.
struct DictationTranscriptTests {
    func hear(_ parts: [String]) -> String {
        var t = DictationTranscript()
        for p in parts { t.heard(p) }
        return t.text
    }

    @Test func revisionsAsItGoesReplace() {
        #expect(hear(["Buy", "Buy milk", "Buy milk and", "Buy milk and eggs"]) == "Buy milk and eggs")
        // The recognizer changes its mind about a word.
        #expect(hear(["Call", "Call Sam", "Call Sam tomorrow", "Call Sam tomorrow at five", "Call Sam tomorrow at 5"]) == "Call Sam tomorrow at 5")
        #expect(hear(["By", "Buy milk"]) == "Buy milk")
    }

    @Test func afterAPauseItsAdded() {
        // Noel: paused, talked again, and what was said first was gone.
        #expect(hear(["Buy milk", "Buy milk and eggs", "Then", "Then call Sam"]) == "Buy milk and eggs Then call Sam")
        // Starting over with the same first word: much shorter is a new transcript too.
        #expect(hear(["Buy milk and eggs today", "Buy", "Buy bread"]) == "Buy milk and eggs today Buy bread")
        // Three in a row.
        #expect(hear(["One two", "Three four", "Five six"]) == "One two Three four Five six")
    }

    /// Juno: Add while dictating left the words in the field, as if nothing was added: the
    /// recognizer's last result came after the field was emptied. Closed, it shows nothing more.
    @Test func afterAddingNothingMoreShows() {
        var t = DictationTranscript()
        #expect(t.heard("Buy milk") == "Buy milk")
        t.close()
        #expect(t.heard("Buy milk and eggs") == nil)
        #expect(t.text == "Buy milk")
        // A new one (the mic on again) starts open.
        var next = DictationTranscript()
        #expect(next.heard("Call Sam") == "Call Sam")
    }

    @Test func nothingHeard() {
        #expect(hear([]) == "")
        #expect(hear([""]) == "")
    }
}
