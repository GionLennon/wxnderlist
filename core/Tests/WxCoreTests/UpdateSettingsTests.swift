import Foundation
import Testing
@testable import WxCore

struct UpdateSettingsTests {
    let key = Data(repeating: 7, count: 32).base64EncodedString()

    @Test func aBuildWithAFeedAndAKeyUpdates() {
        #expect(UpdateSettings(feed: "https://downloads.wxlist.app/mac/appcast.xml", publicKey: key)?.feed.host() == "downloads.wxlist.app")
        #expect(UpdateSettings(info: ["SUFeedURL": "http://localhost:8123/appcast.xml", "SUPublicEDKey": key]) != nil)
    }

    @Test func anythingMissingOrUnsafeDoesNot() {
        #expect(UpdateSettings(info: [:]) == nil)
        #expect(UpdateSettings(feed: "", publicKey: key) == nil)
        #expect(UpdateSettings(feed: "https://wxnderlist.app/a.xml", publicKey: "") == nil)
        #expect(UpdateSettings(feed: "https://wxnderlist.app/a.xml", publicKey: "c2hvcnQ=") == nil)
        #expect(UpdateSettings(feed: "http://wxnderlist.app/a.xml", publicKey: key) == nil)
        #expect(UpdateSettings(feed: "$(WX_UPDATE_FEED)", publicKey: key) == nil)
    }
}
