import AppKit
import Testing
import WxCore
@testable import Wxnderlist

/// The Terms and the Privacy Policy: in the Help menu, and under the ways of signing in to our server.
@MainActor @Suite(.serialized) struct LegalLinksTests {
    @Test func theHelpMenuHasBoth() {
        let help = MainMenu.build().items.compactMap(\.submenu).first { $0.title == "Help" }
        #expect(help?.items.suffix(2).map(\.title) == ["Privacy Policy", "Terms of Service"])
    }

    @Test func signingInToOurServerLinksBoth() {
        let controller = SignInWindowController()
        controller.server = SignInServer()
        #expect(!controller.agree.isHidden)
        let text = controller.agree.attributedStringValue
        var links: [String] = []
        text.enumerateAttribute(.link, in: NSRange(location: 0, length: text.length)) { link, _, _ in
            if let link = link as? URL { links.append(link.absoluteString) }
        }
        #expect(links == ["https://wxnderlist.app/terms", "https://wxnderlist.app/privacy"])
        controller.askForServer()
        #expect(controller.agree.isHidden)
    }
}
