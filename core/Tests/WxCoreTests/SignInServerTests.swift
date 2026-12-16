import Foundation
import Testing
@testable import WxCore

/// fixtures/sign_in_server.json: what the sign-in screen shows about the server, and where it signs in.
@Suite struct SignInServerTests {
    struct Fixture: Decodable {
        struct Expect: Decodable { let field: Bool; let typed: String; let signs_in_to: String?; let tries: [String]?; let says: String?; let offers: String? }
        struct Case: Decodable {
            let why: String, development: Bool?, this_mac: Bool?, preset: String?, last_used: String?, field: Bool?, typed: String?, expect: Expect
        }
        let cases: [Case]
    }
    struct Texts: Decodable { let texts: [String: String] }

    @Test func asTheFixtureSays() throws {
        let texts = try Fixtures.load("sign_in_text.json", as: Texts.self).texts
        for c in try Fixtures.load("sign_in_server.json", as: Fixture.self).cases {
            var s = SignInServer(preset: c.preset, development: c.development ?? false, thisMac: c.this_mac ?? true, lastUsed: c.last_used)
            if c.field != nil { s.useAnother() }
            if let typed = c.typed { s.type(typed) }
            if c.field == false { s.useOurs() }
            #expect(s.showsField == c.expect.field, "\(c.why)")
            #expect(s.typed == c.expect.typed, "\(c.why)")
            #expect(s.link == texts[s.showsField ? "use_ours" : "other_server"], "\(c.why)")
            #expect(s.offersLastUsed == c.expect.offers, "\(c.why)")
            let address: SignInServer.Address = try c.expect.signs_in_to.map { .known($0) } ?? c.expect.tries.map { .find($0) } ?? .missing(try #require(texts[c.expect.says ?? ""]))
            #expect(s.address == address, "\(c.why)")
        }
    }

    let none = SignInOptions(apple: false, emailCodes: false, newAccounts: false, tryIt: false)
    let all = SignInOptions(apple: true, appleWeb: true, emailCodes: true, newAccounts: true, tryIt: true)

    @Test func anAnswerSaysWhereAndWhat() {
        var s = SignInServer()
        s.useAnother()
        s.type("nas:4000")
        s.answered("http://nas:4000", none, for: s.key)
        #expect(s.address == .known("http://nas:4000"))
        #expect(s.toAsk == [])
        #expect(s.offer(builtInApple: true) == SignInOffer(none, server: "http://nas:4000", builtInApple: true))
    }

    /// From one address that answered to another, the screen changes once: when the next one answers.
    @Test func noFlickerWhileTyping() {
        var s = SignInServer()
        s.useAnother()
        #expect(!s.offer(builtInApple: false).apple)
        s.type("wx.example.com")
        s.answered("https://wx.example.com", none, for: s.key)
        let looked = s.offer(builtInApple: false)
        for typed in ["wx.example.co", "wx.example.c", "wx.example.", "wx.example.o", "wx.example.or", "wx.example.org"] {
            s.type(typed)
            #expect(s.offer(builtInApple: false) == looked, "\(typed)")
        }
        // What it looks like is only looks: signing in finds the new address first.
        #expect(s.address == .find(["https://wx.example.org"]))
        s.answered("https://wx.example.org", all, for: "wx.example.org")
        #expect(s.offer(builtInApple: false).apple)
        // Emptied, it's a new start; back at the first one, its answer is still here.
        s.type("")
        #expect(s.offer(builtInApple: false).emailCodes && !s.offer(builtInApple: false).apple)
        s.type("wx.example.com")
        #expect(s.offer(builtInApple: false) == looked)
    }

    @Test func aLateAnswerBelongsToItsOwnAddress() {
        var s = SignInServer()
        s.useAnother()
        s.type("a.example.com")
        let asked = s.key
        s.type("b.example.com")
        s.answered("https://a.example.com", none, for: asked)
        #expect(s.address == .find(["https://b.example.com"]))
        #expect(s.offer(builtInApple: true).emailCodes)
    }

    /// Back to ours and to the field again: what was typed is still there, and each shows its own.
    @Test func backAndForthKeepsWhatWasTyped() {
        var s = SignInServer()
        s.answered(ServerChoice.productionURL, all, for: s.key)
        s.useAnother()
        s.type("wx.example.com")
        s.answered("https://wx.example.com", none, for: s.key)
        s.useOurs()
        #expect(s.address == .known(ServerChoice.productionURL))
        #expect(s.offer(builtInApple: true).apple && s.offer(builtInApple: true).tryIt)
        s.useAnother()
        #expect(s.typed == "wx.example.com")
        #expect(s.address == .known("https://wx.example.com"))
        #expect(!s.offer(builtInApple: true).emailCodes)
    }

    /// Asked while typing only once it could be a whole address; a sign-in button asks any.
    @Test func whatIsAskedWhileTyping() {
        var s = SignInServer()
        #expect(s.toAsk == [ServerChoice.productionURL])
        s.useAnother()
        for typed in ["", "w", "wx", "not an address.", "ftp://x.example.com"] {
            s.type(typed)
            #expect(s.toAsk == [], "\(typed)")
        }
        for typed in ["wx.example.com", "nas:4000", "http://nas", "localhost"] {
            s.type(typed)
            #expect(!s.toAsk.isEmpty, "\(typed)")
        }
    }

    @Test func nothingAnswered() {
        var s = SignInServer()
        s.useAnother()
        s.type("wx.example.com")
        #expect(s.nothingAnswered == "Nothing answered at wx.example.com. Check the address, and that the server is on. If it has no https, type http:// in front of the address.")
        for typed in ["nas.local:4000", "http://nas.local:4000"] {
            s.type(typed)
            #expect(s.nothingAnswered == "Nothing answered at nas.local:4000. Check the address, and that the server is on.")
        }
    }

    @Test func theLastServerIsRememberedAndOursIsnt() throws {
        let name = "wx-test-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        #expect(LastServer.saved(in: defaults) == nil)
        LastServer.save("http://nas.local:4000", in: defaults)
        LastServer.save(ServerChoice.productionURL, in: defaults)
        LastServer.save("https://app.wxnderlist.app", in: defaults)
        #expect(LastServer.saved(in: defaults) == "http://nas.local:4000")
        LastServer.forget(in: defaults)
        #expect(LastServer.saved(in: defaults) == nil)
    }

    @Test func quickChoicesOnlyInDevelopment() {
        #expect(ServerChoice.quick(development: false) == [])
        #expect(ServerChoice.quick(development: true) == [.production, .staging, .thisMac])
        #expect(ServerChoice.quick(development: true, thisMac: false) == [.production, .staging])
    }
}
