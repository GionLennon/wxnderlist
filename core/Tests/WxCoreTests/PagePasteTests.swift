import Foundation
import Testing
@testable import WxCore

@Suite struct PagePasteTests {
    let messagesPath = "file:///var/mobile/Library/SMS/Attachments/ec/12/0E49/PNG%20image.png"

    @Test func aPictureFromMessagesIsThePictureNotItsPath() {
        #expect(PagePaste.decide(hasImage: true, urls: [URL(string: messagesPath)!], text: messagesPath) == .picture)
        #expect(PagePaste.decide(hasImage: true, urls: [], text: messagesPath) == .picture)
    }

    @Test func aFileAddressAloneIsThatFile() {
        let url = URL(string: messagesPath)!
        #expect(PagePaste.decide(hasImage: false, urls: [], text: messagesPath) == .files([url]))
        #expect(PagePaste.decide(hasImage: false, urls: [url], text: nil) == .files([url]))
    }

    @Test func aPictureFromAWebPageIsThePicture() {
        #expect(PagePaste.decide(hasImage: true, urls: [URL(string: "https://example.com/a.png")!], text: "https://example.com/a.png") == .picture)
        #expect(PagePaste.decide(hasImage: true, urls: [], text: nil) == .picture)
    }

    @Test func wordsWithAPictureAreWords() {
        // Rich text copied from a page can carry a picture of itself: the words are what's meant.
        #expect(PagePaste.decide(hasImage: true, urls: [], text: "Grout the bathroom") == .text("Grout the bathroom"))
    }

    @Test func textAndWebAddressesAreTyped() {
        #expect(PagePaste.decide(hasImage: false, urls: [], text: "hello") == .text("hello"))
        #expect(PagePaste.decide(hasImage: false, urls: [URL(string: "https://example.com")!], text: "https://example.com") == .text("https://example.com"))
        #expect(PagePaste.decide(hasImage: false, urls: [], text: nil) == .nothing)
    }
}
