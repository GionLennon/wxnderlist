import Foundation
import Testing
@testable import WxCore

/// `wx login --agent`'s own decisions. The server's half is agent_sign_in_test.exs, and the two
/// together run against a real server in bin/agent-sign-in-check.
@Suite struct AgentSignInTests {
    @Test func itOpensABrowserOnlyWhereThePersonIs() {
        let opens = { AgentSignIn.opensBrowser(noBrowser: $0, environment: $1, linux: $2) }
        #expect(opens(false, [:], false))
        #expect(!opens(true, [:], false))
        // Over SSH the page would open on the computer at the other end.
        #expect(!opens(false, ["SSH_CONNECTION": "10.0.0.2 50000 10.0.0.3 22"], false))
        #expect(!opens(false, ["SSH_TTY": "/dev/ttys001"], false))
        #expect(opens(false, ["SSH_TTY": ""], false))
        // Linux: only with a screen.
        #expect(!opens(false, [:], true))
        #expect(opens(false, ["DISPLAY": ":0"], true) && opens(false, ["WAYLAND_DISPLAY": "wayland-0"], true))
    }

    @Test func whatItPrintsHasTheLinkAndCodeAndNeverTheToken() {
        let request = AgentSignIn.Request(token: "secret-token", code: "BCDF-GHJK", expires: Date().addingTimeInterval(900), server: URL(string: "https://lists.example.org")!)
        for opened in [true, false] {
            let text = AgentSignIn.instructions(request, opened: opened)
            #expect(text.contains("https://lists.example.org/connect/BCDF-GHJK") && text.contains("code: BCDF-GHJK") && text.contains("15 minutes"))
            #expect(!text.contains("secret-token"))
            #expect(text.contains("type the code") == !opened)
        }
    }

    @Test func tokensAreLongURLSafeAndNew() {
        let tokens = Set((0..<200).map { _ in AgentSignIn.newToken() })
        #expect(tokens.count == 200)
        #expect(tokens.allSatisfy { $0.count == 43 && $0.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") } })
    }
}
