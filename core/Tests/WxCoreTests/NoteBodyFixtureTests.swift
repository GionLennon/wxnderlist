import Foundation
import Testing
@testable import WxCore

struct NoteBodyFixtures: Decodable {
    struct Body: Decodable {
        let made_by: String
        let body: String
        let text: String
    }
    let bodies: [Body]
}

@Suite struct NoteBodyFixtureTests {
    /// The same note bodies the Elixir tests use: made by Swift, JavaScript
    /// (the web) and Elixir (the server's Rust NIF). Each must load here, read
    /// back its text, take an edit, and merge with a concurrent edit.
    @Test func readsEditsAndMergesBodiesFromEveryImplementation() throws {
        let fixtures = try Fixtures.load("note_bodies.json", as: NoteBodyFixtures.self)
        #expect(fixtures.bodies.count == 3)
        for f in fixtures.bodies {
            let bytes = try #require(Data(base64Encoded: f.body))
            let doc = try NoteDocument(bytes: bytes)
            #expect(doc.text == f.text, "\(f.made_by)")
            #expect(doc.checklist.count == 2, "\(f.made_by)")

            let mine = try NoteDocument(bytes: bytes)
            try mine.setText(f.text + "\n- [ ] added in Swift")
            let theirs = try NoteDocument(bytes: bytes)
            try theirs.setText("Title\n" + f.text)
            try mine.merge(theirs)
            #expect(mine.text == "Title\n" + f.text + "\n- [ ] added in Swift", "\(f.made_by)")
        }
    }
}
