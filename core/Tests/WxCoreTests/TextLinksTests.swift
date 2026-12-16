import Foundation
import Testing
@testable import WxCore

// Links in text come from NSDataDetector, which Linux doesn't have: there TextLinks finds none (docs/linux.md).
#if canImport(Darwin)
@Suite struct TextLinksTests {
    @Test func findsWrittenAddresses() {
        let text = "How to get there: https://claude.ai/artifact/FakeExampleArtifactId0000, or mail mailto:sam@example.com."
        let found = TextLinks.find(in: text)
        #expect(found.map(\.url.absoluteString) == ["https://claude.ai/artifact/FakeExampleArtifactId0000", "mailto:sam@example.com"])
        // The range is the address alone (not the comma or full stop after it).
        #expect((text as NSString).substring(with: found[0].range) == "https://claude.ai/artifact/FakeExampleArtifactId0000")
    }

    @Test func leavesBareWebWordsAndOtherSchemesAlone() {
        #expect(TextLinks.find(in: "see example.com or sam@example.com").isEmpty)
        #expect(TextLinks.find(in: "ftp://example.com/file").isEmpty)
        #expect(TextLinks.find(in: "").isEmpty)
    }

    /// Apple's data detectors: a street address opens in Maps, a phone number calls, a flight
    /// shows its status.
    @Test func findsAddressesPhoneNumbersAndFlights() throws {
        let text = "Meet at 1 Infinite Loop, Cupertino, CA 95014. Call (415) 555-0132 first. Landing on UA 123."
        let found = TextLinks.find(in: text)
        let ns = text as NSString
        let byText = Dictionary(found.map { (ns.substring(with: $0.range), $0.url.absoluteString) }, uniquingKeysWith: { a, _ in a })
        let address = try #require(byText.first { $0.key.contains("Infinite Loop") })
        #expect(address.value.hasPrefix("https://maps.apple.com/?q=1%20Infinite%20Loop"), "\(address)")
        #expect(byText["(415) 555-0132"] == "tel:4155550132", "\(byText)")
        let flight = try #require(byText.first { $0.key.contains("123") && $0.value.contains("google") }, "\(byText)")
        #expect(flight.value.contains("flight"))
    }

    @Test func countsInUTF16() {
        let text = "🎉 http://example.com"
        let found = TextLinks.find(in: text)
        #expect(found.first?.range == NSRange(location: 3, length: 18))
    }
}
#endif
