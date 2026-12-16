import Foundation
import Testing
@testable import WxCore

/// fixtures/sign_in_offer.json: which ways of signing in a server's screen shows.
@Suite struct SignInOfferTests {
    struct Fixture: Decodable {
        struct Shows: Decodable { let apple: Bool; let email_codes: Bool; let new_accounts: Bool; let try_it: Bool }
        struct Case: Decodable { let why: String; let server: String; let options: SignInOptions?; let built_in_apple: Bool; let shows: Shows }
        let cases: [Case]
    }

    @Test func asTheFixtureSays() throws {
        for c in try Fixtures.load("sign_in_offer.json", as: Fixture.self).cases {
            let offer = SignInOffer(c.options, server: c.server, builtInApple: c.built_in_apple)
            #expect(offer.apple == c.shows.apple, "\(c.why)")
            #expect(offer.emailCodes == c.shows.email_codes, "\(c.why)")
            #expect(offer.newAccounts == c.shows.new_accounts, "\(c.why)")
            #expect(offer.tryIt == c.shows.try_it, "\(c.why)")
        }
    }
}
