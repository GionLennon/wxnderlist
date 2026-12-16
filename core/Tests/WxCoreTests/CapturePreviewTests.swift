import Foundation
import Testing
@testable import WxCore

struct CapturePreviewTests {
    @Test func aPageSaysItsSiteAndDescription() throws {
        let item = try #require(SharedInbox.Item.from(text: nil, url: "https://www.example.com/tiles?x=1", pageTitle: "Tiles"))
        let bare = try #require(CapturePreview(item))
        #expect(bare.site == "🔗 example.com" && bare.description == nil && bare.fetches)
        // The page as read on this device says what it is.
        let read = try #require(CapturePreview(item, preview: LinkPreview(title: "Tiles", description: "  Warm grey tiles.  ")))
        #expect(read.description == "Warm grey tiles.")
        // What came with the capture (a browser extension) wins.
        var told = item
        told.linkDescription = "From the extension"
        #expect(CapturePreview(told, preview: LinkPreview(description: "From the page"))?.description == "From the extension")
    }

    @Test func anEmailIsNotFetchedAndNoLinkIsNoPreview() throws {
        let mail = SharedInbox.Item.email(subject: "Icons", sender: "Juno", messageID: "<a@b>")
        let preview = try #require(CapturePreview(mail))
        #expect(preview.site.hasPrefix("✉ ") && !preview.fetches)
        #expect(CapturePreview(SharedInbox.Item(title: "Just words")) == nil)
    }
}
