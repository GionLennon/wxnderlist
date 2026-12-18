import Foundation
import Testing
@testable import WxCore

@Suite struct SignInLinkTests {
    struct Vectors: Decodable {
        struct App: Decodable { let server: String; let token: String; let link: String }
        struct Parse: Decodable { let input: String; let server: String?; let token: String?; let name: String?; let why: String? }
        let app: [App]
        let parse: [Parse]
    }

    let vectors = try! Fixtures.load("sign_in_links.json", as: Vectors.self)

    @Test func readsWhatTheServerMakes() {
        for c in vectors.app {
            let link = SignInLink(c.link)
            #expect(link?.server == c.server)
            #expect(link?.token == c.token)
            #expect(SignInLink.isSignIn(URL(string: c.link)!))
        }
    }

    @Test func readsGoodLinksAndRefusesTheRest() {
        for c in vectors.parse {
            let link = SignInLink(c.input)
            #expect(link?.server == c.server, "\(c.input.debugDescription) \(c.why ?? "")")
            #expect(link?.token == c.token, "\(c.input.debugDescription)")
            #expect(link?.serverName == c.name, "\(c.input.debugDescription)")
        }
    }

    let link = SignInLink("wxnderlist://sign-in?server=https%3A%2F%2Fwx.example.com&token=q7Zk3_xA9-bTfW2mLd8RsE4uYh6NcJ1p")!

    @Test func signedOutItAsks() {
        let q = SignInLinkQuestion(link, email: "ann@example.com", current: nil)
        #expect(q.title == "Sign in to wx.example.com as ann@example.com?")
        #expect(q.button == "Sign In")
        #expect(!q.destructive)
    }

    /// An iPhone shows two lines of an alert's title: a long server or email can't push the other out.
    @Test func aLongServerOrEmailIsStillShownWhole() {
        let host = "app.wxlist.app." + String(repeating: "a", count: 40) + ".example.com"
        let long = SignInLink("https://\(host)/sign_in/\(link.token)")!
        for (l, email) in [(long, "ann@example.com"), (link, String(repeating: "a", count: 60) + "@example.com")] {
            for current in [nil, SignInLinkAccount(server: "https://app.wxlist.app", emails: ["bob@example.com"], isGuest: false), SignInLinkAccount(server: "https://app.wxlist.app", emails: [], isGuest: true)] {
                let q = SignInLinkQuestion(l, email: email, current: current)
                #expect(q.title.count <= SignInLinkQuestion.titleFits)
                #expect(q.message.contains(l.serverName) && q.message.contains(email))
            }
        }
    }

    @Test func alreadySignedInThereThereIsNothingToDo() {
        for server in ["https://wx.example.com", "https://WX.example.com/"] {
            let q = SignInLinkQuestion(link, email: "Ann@example.com", current: .init(server: server, emails: ["avery@example.com", "ann@example.com"], isGuest: false))
            #expect(q.button == nil)
            #expect(q.title == "You're already signed in")
        }
    }

    @Test func switchingSaysWhatHappens() {
        // Another account on the same server, the same email on another server, another port.
        for (server, email) in [("https://wx.example.com", "bob@example.com"), ("https://app.wxlist.app", "ann@example.com"), ("https://wx.example.com:8443", "ann@example.com")] {
            let q = SignInLinkQuestion(link, email: "ann@example.com", current: .init(server: server, emails: [email], isGuest: false))
            #expect(q.title == "Switch accounts?")
            #expect(q.message.hasPrefix("The link signs in to wx.example.com as ann@example.com.\n\n"))
            #expect(q.message.contains("as \(email)") && q.message.contains("sent there first"))
            #expect(q.button == "Sign Out and Switch")
        }
    }

    @Test func aGuestIsToldTheirListsAreLost() {
        let q = SignInLinkQuestion(link, email: "ann@example.com", current: .init(server: "https://wx.example.com", emails: ["x@guests.wxnderlist.invalid"], isGuest: true))
        #expect(q.destructive)
        #expect(q.message.contains("lost") && q.message.contains("add your email"))
        // A guest adding a device of their own: the stand-in address isn't shown.
        #expect(SignInLinkQuestion(link, email: "x@guests.wxnderlist.invalid", current: nil).title == "Sign in to wx.example.com as your account there?")
    }

    /// Any server can answer, with any text: only an address goes in the question.
    @Test func onlyAnEmailIsShown() {
        for good in ["ann@example.com", "ann+wx@example.com", "zoë@example.com"] { #expect(EmailAuth.plausible(good)) }
        for bad in ["", "ann", "ann@example.com to win a prize", "a@b@c", "ann@example.com\nNow", "ann\u{202E}@example.com", "ann\u{200B}@example.com", String(repeating: "a", count: 300) + "@example.com"] {
            #expect(!EmailAuth.plausible(bad), "\(bad.debugDescription)")
        }
    }

    // ── Switching never loses changes ──

    final class Calls { var log: [String] = []; var sends: [Bool]; init(_ sends: [Bool]) { self.sends = sends } }

    func run(_ calls: Calls, leaving: String?) async throws {
        _ = try await EmailAuth.signIn(with: link, device: "Test", leaving: leaving, send: {
            calls.log.append("send")
            return calls.sends.removeFirst()
        }, exchange: { _, _, _ in
            calls.log.append("exchange")
            return SignedIn(session: .init(token: "t", userID: "u"))
        }, undo: { _, _ in calls.log.append("undo") })
    }

    @Test func signedOutJustSignsIn() async throws {
        let calls = Calls([])
        try await run(calls, leaving: nil)
        #expect(calls.log == ["exchange"])
    }

    @Test func changesAreSentBeforeTheLinkIsUsedAndAgainAfter() async throws {
        let calls = Calls([true, true])
        try await run(calls, leaving: "https://app.wxlist.app")
        #expect(calls.log == ["send", "exchange", "send"])
    }

    @Test func unsentChangesStopItWithTheLinkUnused() async {
        let calls = Calls([false])
        await #expect(throws: SignInLink.Problem.unsentChanges(server: "app.wxlist.app")) { try await run(calls, leaving: "https://app.wxlist.app") }
        #expect(calls.log == ["send"])
    }

    @Test func aChangeMadeMeanwhileStopsItAndSignsTheNewDeviceOut() async {
        let calls = Calls([true, false])
        await #expect(throws: SignInLink.Problem.lateChanges(server: "app.wxlist.app")) { try await run(calls, leaving: "https://app.wxlist.app") }
        #expect(calls.log == ["send", "exchange", "send", "undo"])
    }

    @Test func problemsInPlainWords() {
        #expect(link.describe(ApiError(status: 401, body: ["error": "expired"])).contains("expired or was already used"))
        // An older server has no such request: its catch-all says unauthorized.
        #expect(link.describe(ApiError(status: 401, body: ["error": "unauthorized"])).contains("Sign in with your email and a code"))
        #expect(link.describe(ApiError(status: 429, body: ["error": "rate_limited", "message": "Too many sign-in links opened at once. Try again in an hour."])).contains("Try again in an hour"))
        #expect(link.describe(URLError(.cannotConnectToHost)).hasPrefix("Couldn't reach wx.example.com"))
        for error in [ApiError(status: 401, body: ["error": "expired"]) as Error, URLError(.timedOut), SignInLink.Problem.oddAnswer] {
            #expect(!link.describe(error).contains(link.token))
        }
    }
}
