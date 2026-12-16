import Foundation
import Testing
@testable import WxCore

/// `wx login`'s server: never localhost unless asked (--dev), and every error names the server.
@Suite struct LoginServerTests {
    @Test func theServerGivenWinsThenTheEnvironmentThenDev() throws {
        #expect(try LoginServer.resolve(server: "https://wx.example.com/", environment: "http://other:1", dev: true).absoluteString == "https://wx.example.com")
        #expect(try LoginServer.resolve(server: nil, environment: "http://lists.local:4100", dev: false).absoluteString == "http://lists.local:4100")
        #expect(try LoginServer.resolve(server: "  ", environment: "", dev: true).absoluteString == "http://localhost:4000")
    }

    @Test func defaultIsTheServerTheAppsStartOn() throws {
        for word in ["default", "Default", " default "] {
            #expect(try LoginServer.resolve(server: word, environment: "http://other:1", dev: true).absoluteString == ServerChoice.productionURL)
        }
        #expect(try LoginServer.resolve(server: nil, environment: "default", dev: false).absoluteString == ServerChoice.productionURL)
        #expect(LoginServer.Problem.none.description.contains("--server default"))
    }

    @Test func withNoServerAndNoDevItStopsAndSaysHowToGiveOne() {
        #expect(throws: LoginServer.Problem.none) { try LoginServer.resolve(server: nil, environment: nil, dev: false) }
        #expect(throws: LoginServer.Problem.none) { try LoginServer.resolve(server: "", environment: "", dev: false) }
        let message = LoginServer.Problem.none.description
        #expect(message.contains("--server") && message.contains("--dev"))
        #expect(throws: LoginServer.Problem.notAnAddress("wx.example.com")) { try LoginServer.resolve(server: "wx.example.com", environment: nil, dev: false) }
        #expect(throws: LoginServer.Problem.notAnAddress("ftp://x.org")) { try LoginServer.resolve(server: "ftp://x.org", environment: nil, dev: false) }
    }

    @Test func errorsNameTheServerTheyTried() {
        let server = "http://localhost:4000"
        let crashed = LoginServer.describe(ApiError(status: 500, body: .null), server: server, withToken: true)
        #expect(crashed.hasPrefix("http://localhost:4000 had a problem (500)"))
        #expect(crashed.contains("--server"))
        let unreachable = LoginServer.describe(URLError(.cannotConnectToHost), server: server)
        #expect(unreachable.hasPrefix("Couldn't reach http://localhost:4000"))
        #expect(LoginServer.describe(ApiError(status: 401, body: .null), server: "https://wx.example.com", withToken: true)
            == "That token doesn't work on https://wx.example.com. Is it from this server? Give the right one with --server.")
        #expect(LoginServer.describe(ApiError(status: 422, body: ["message": "Bad email"]), server: server).contains(server))
    }
}
