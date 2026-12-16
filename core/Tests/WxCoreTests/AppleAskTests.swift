#if canImport(CryptoKit)
import Foundation
import Testing
@testable import WxCore

/// fixtures/apple_nonce.json: what ties Apple's sign-in to the server it's for.
@Suite struct AppleAskTests {
    struct Fixture: Decodable {
        struct Case: Decodable { let server: String; let secret: String; let nonce: String }
        let cases: [Case]
    }

    @Test func asTheFixtureSays() throws {
        for c in try Fixtures.load("apple_nonce.json", as: Fixture.self).cases {
            #expect(AppleAsk(server: c.server, secret: c.secret).nonce == c.nonce, "\(c.server)")
        }
    }

    @Test func everyAskHasItsOwnSecret() {
        let server = ServerChoice.productionURL
        let asks = (0..<20).map { _ in AppleAsk(server: server) }
        #expect(Set(asks.map(\.secret)).count == 20)
        #expect(asks.allSatisfy { $0.secret.count >= 43 })
    }

    /// Wherever Apple's own button shows, the ask is for the server it signs in to.
    @Test func theScreensServer() {
        #expect(SignInServer().appleServer == ServerChoice.productionURL)
        var typed = SignInServer()
        typed.useAnother()
        #expect(typed.appleServer == "")
        typed.type("app.wxnderlist.app")
        #expect(typed.offer(builtInApple: true).apple)
        #expect(URL(string: typed.appleServer)?.host() == "app.wxnderlist.app")
        typed.answered("https://app.wxnderlist.app", SignInOptions(apple: true), for: typed.key)
        #expect(typed.appleServer == "https://app.wxnderlist.app")
    }
}
#endif
