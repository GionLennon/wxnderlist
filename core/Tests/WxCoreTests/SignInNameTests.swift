import Foundation
import Testing
@testable import WxCore

/// The name step after signing in: asked only for a new account whose name is a guess.
struct SignInNameTests {
    func reply(_ json: String) throws -> JSONValue { try JSONDecoder().decode(JSONValue.self, from: Data(json.utf8)) }

    @Test func aNewAccountSaysSoWithItsGuessedName() throws {
        let signedIn = try SignedIn(reply: reply(#"{"token":"t","user_id":"u","new_user":true,"new_account":true,"name":"Pat Lee"}"#))
        #expect(signedIn.session.token == "t" && signedIn.session.userID == "u")
        #expect(signedIn.newAccount)
        #expect(signedIn.suggestedName == "Pat Lee")
        #expect(signedIn.email == nil)
    }

    /// A name the server kept from a machine-made address isn't offered: the field starts empty.
    @Test func aMachineMadeNameIsNotOffered() throws {
        let signedIn = try SignedIn(reply: reply(#"{"token":"t","user_id":"u","new_user":true,"new_account":true,"name":"Ann.iphone.1797185586"}"#))
        #expect(signedIn.name == "Ann.iphone.1797185586")
        #expect(signedIn.suggestedName == "")
    }

    struct GuessFixture: Decodable {
        struct Case: Decodable { let input: String; let expect: String? }
        let cases: [Case]
    }

    /// fixtures/sign_in_name.json: the same cases the server's Wx.SignInName passes.
    @Test func guessesOnlyPlausibleNames() throws {
        let fixture = try Fixtures.load("sign_in_name.json", as: GuessFixture.self)
        #expect(fixture.cases.count > 20)
        for c in fixture.cases {
            #expect(SignInName.guess(c.input) == c.expect, "\(c.input)")
        }
    }

    @Test func anExistingAccountIsNeverAsked() throws {
        let signedIn = try SignedIn(reply: reply(#"{"token":"t","user_id":"u","new_user":false,"new_account":false,"name":"Ann"}"#))
        #expect(!signedIn.newAccount)
        #expect(signedIn.name == "Ann")
    }

    @Test func appleSaysTheAddress() throws {
        let signedIn = try SignedIn(reply: reply(#"{"token":"t","user_id":"u","email":"pat@example.com","new_user":true,"new_account":true,"name":"Pat"}"#))
        #expect(signedIn.email == "pat@example.com" && signedIn.newAccount && signedIn.suggestedName == "Pat")
    }

    /// A server from before the name step: new_user only (it named the account at the code step). Nothing to ask.
    @Test func anOlderServerAsksNothing() throws {
        let signedIn = try SignedIn(reply: reply(#"{"token":"t","user_id":"u","new_user":true}"#))
        #expect(!signedIn.newAccount)
        #expect(signedIn.name == nil && signedIn.suggestedName == "")
    }

    @Test func aReplyWithoutATokenIsAnError() throws {
        #expect(throws: ApiError.self) { try SignedIn(reply: reply(#"{"error":"expired"}"#)) }
    }

    @Test func continueSavesOnlyARealChange() {
        #expect(SignInName.toSave(typed: " Pat Lee ", guess: "Pat.lee") == "Pat Lee")
        // Blank, or the guess untouched: the guess stays, nothing to write.
        #expect(SignInName.toSave(typed: "  ", guess: "Pat.lee") == nil)
        #expect(SignInName.toSave(typed: "Pat.lee", guess: "Pat.lee") == nil)
        #expect(SignInName.toSave(typed: "Pat", guess: nil) == "Pat")
    }
}

/// Against a running server (WX_SERVER_URL): a new account by code, asked its name, renamed before its first sync.
@Suite(.enabled(if: serverURL != nil), .serialized)
struct SignInNameServerTests {
    @Test func aNewAccountIsAskedOnceAndContinueRenamesIt() async throws {
        let url = try #require(serverURL)
        let email = "pat-\(UUIDv7.generate())@example.com"
        let code = try #require(try await EmailAuth.start(baseURL: url, email: email).devCode)
        let signedIn = try await EmailAuth.verifyCode(baseURL: url, email: email, code: code, device: "Test")
        #expect(signedIn.newAccount)
        // pat-<digits>@: machine-made, so nothing is offered (the server keeps the local part as its name).
        #expect(signedIn.suggestedName == "")
        #expect(signedIn.name == "P" + email.split(separator: "@")[0].dropFirst())

        // Continue before the first sync: the account's row isn't here yet.
        let phone = try await Device.with(signedIn.session)
        try await phone.engine.renameNewAccount(to: "Pat Lee")
        try await phone.engine.sync()
        let laptop = try await Device.with(try await EmailAuth.verifyCode(baseURL: url, email: email, code: try #require(try await EmailAuth.start(baseURL: url, email: email).devCode)).session)
        try await laptop.engine.sync()
        #expect(try laptop.store.fetch(UserRecord.self, id: laptop.engine.userID)?.name == "Pat Lee")
    }

    @Test func anExistingAccountIsNotAsked() async throws {
        let url = try #require(serverURL)
        let email = "ann-\(UUIDv7.generate())@example.com"
        _ = try await DevAuth.signIn(baseURL: url, email: email, name: "Ann")
        let code = try #require(try await EmailAuth.start(baseURL: url, email: email).devCode)
        let signedIn = try await EmailAuth.verifyCode(baseURL: url, email: email, code: code)
        #expect(!signedIn.newAccount)
        #expect(signedIn.name == "Ann")
    }
}
