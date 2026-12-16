import Foundation
import Testing
@testable import WxCore

/// fixtures/sign_in_text.json: the words the web's Wx.SignInText shows too.
struct SignInTextTests {
    struct Fixture: Decodable { let texts: [String: String] }

    @Test func theSameWordsAsTheFixture() throws {
        let t = try Fixtures.load("sign_in_text.json", as: Fixture.self).texts
        #expect(t["tagline"] == SignInText.tagline)
        #expect(t["email_button"] == SignInText.emailButton)
        #expect(t["code_button"] == SignInText.codeButton)
        #expect(t["apple_button"] == SignInText.appleButton)
        #expect(t["new_here"] == SignInText.newHere)
        #expect(t["other_server"] == SignInText.otherServer)
        #expect(t["use_ours"] == SignInText.useOurs)
        #expect(t["server_example"] == SignInText.serverExample)
        #expect(t["server_missing"] == SignInText.serverMissing)
        #expect(t["not_a_server"] == SignInText.notAServer)
        #expect(t["nothing_answered"]?.replacingOccurrences(of: "%@", with: "x") == SignInText.nothingAnswered(at: "x"))
        #expect(t["without_https"] == SignInText.withoutHTTPS)
        #expect(t["no_email"] == SignInText.noEmail)
        #expect(t["or_code"] == SignInText.orCode)
        #expect(t["ask_to_be_added"] == SignInText.askToBeAdded)
        #expect(t.count == 15)
    }
}
