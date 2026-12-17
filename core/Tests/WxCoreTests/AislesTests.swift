import Foundation
import Testing
@testable import WxCore

@Suite struct AislesTests {
    struct Case: Decodable { let title: String; let aisle: String? }
    struct File: Decodable { let cases: [Case] }

    /// The same lines the server's `Wx.Aisles` is tested with (`fixtures/aisles.json`).
    @Test func guessesLikeTheServer() throws {
        let file = try Fixtures.load("aisles.json", as: File.self)
        let wrong = file.cases.filter { Aisles.guess($0.title) != $0.aisle }.map { "\($0.title): \(Aisles.guess($0.title) ?? "nil") not \($0.aisle ?? "nil")" }
        #expect(wrong == [])
        #expect(file.cases.count > 40)
    }

    @Test func aislesAreInWalkingOrder() {
        #expect(Aisles.ids.first == "produce" && Aisles.ids.last == "other")
        #expect(Aisles.label("other") == "Andere" && Aisles.label(nil) == "Andere")
        #expect(Aisles.rank("dairy") < Aisles.rank("meat") && Aisles.rank("nonsense") == Aisles.rank("other"))
    }

    @Test func shownFallsBackToTheNameThenOther() {
        #expect(Aisles.shown("meat", title: "Milch") == "meat")
        #expect(Aisles.shown(nil, title: "Milch") == "dairy")
        #expect(Aisles.shown("bogus", title: "Dingsbums") == "other")
    }

    @Test func keyIgnoresCaseAccentsSpacesAndOneFullStop() {
        for name in ["Milch", " milch. ", "MILCH", "Mılch".replacingOccurrences(of: "ı", with: "i"), "Mi lch".replacingOccurrences(of: " ", with: "")] {
            #expect(Aisles.key(name) == "milch")
        }
        #expect(Aisles.key("Crème  fraîche") == "creme fraiche")
    }
}
