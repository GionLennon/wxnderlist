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
        #expect(t["agree"] == SignInText.agree)
        #expect(t["terms"] == SignInText.terms)
        #expect(t["terms_url"] == SignInText.termsURL)
        #expect(t["privacy"] == SignInText.privacy)
        #expect(t["privacy_url"] == SignInText.privacyURL)
        #expect(t.count == 20)
    }

    @Test func theAgreementLinksBothPages() {
        let text = SignInText.agreement
        #expect(String(text.characters) == "By continuing, you agree to our Terms of Service. Our Privacy Policy says what we do with your data.")
        let links = text.runs.compactMap { run in run.link.map { (String(text[run.range].characters), $0.absoluteString) } }
        #expect(links.map(\.0) == ["Terms of Service", "Privacy Policy"])
        #expect(links.map(\.1) == ["https://wxnderlist.app/terms", "https://wxnderlist.app/privacy"])
    }

    /// Only our servers ask: whoever runs another one sets its rules.
    @Test func onlyOurServersAskToAgree() {
        var server = SignInServer()
        #expect(server.asksToAgree)
        server.useAnother()
        #expect(!server.asksToAgree)
        server.type("wx.example.com")
        #expect(!server.asksToAgree)
        server.type("app.wxlist.app")
        #expect(server.asksToAgree)
        server.type("https://app.wxnderlist.app/")
        #expect(server.asksToAgree)
        server.type("wx.example.com")
        server.useOurs()
        #expect(server.asksToAgree)
    }
}
