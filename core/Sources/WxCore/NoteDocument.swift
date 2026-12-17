import Automerge
import Foundation

/// A note body: an Automerge document with one text object, `text`, holding
/// Markdown-style text. Checklist items are lines like `- [ ] milk` / `- [x] eggs`.
///
/// Edits go through `setText`, which turns the new text into the smallest
/// Automerge text changes, so concurrent edits from other devices merge
/// character by character instead of one replacing the other.
public final class NoteDocument: @unchecked Sendable {
    public let doc: Document
    let textID: ObjId

    /// A new, empty note.
    public init(text: String = "") throws {
        doc = Document()
        textID = try doc.putObject(obj: .ROOT, key: "text", ty: .Text)
        if !text.isEmpty { try doc.updateText(obj: textID, value: text) }
    }

    /// An existing note from its saved bytes.
    public init(bytes: Data) throws {
        doc = try Document(bytes)
        if case .Object(let id, .Text)? = try doc.get(obj: .ROOT, key: "text") {
            textID = id
        } else {
            textID = try doc.putObject(obj: .ROOT, key: "text", ty: .Text)
        }
    }

    public var text: String {
        (try? doc.text(obj: textID)) ?? ""
    }

    public func setText(_ new: String) throws {
        try doc.updateText(obj: textID, value: new)
    }

    /// Merges another copy of the same note (from the server or a peer).
    public func merge(_ other: NoteDocument) throws {
        try doc.merge(other: other.doc)
    }

    public func merge(bytes: Data) throws {
        try merge(NoteDocument(bytes: bytes))
    }

    public func save() -> Data { doc.save() }

    // MARK: Checklists

    static var checklistLine: Regex<(Substring, Substring, Substring)> { /^\s*[-*] \[( |x|X)\] (.*)$/ }

    public static func checklist(in text: String) -> [ChecklistItem] {
        text.split(separator: "\n", omittingEmptySubsequences: false).compactMap { line in
            guard let match = String(line).wholeMatch(of: checklistLine) else { return nil }
            return ChecklistItem(text: String(match.output.2), checked: match.output.1 != " ")
        }
    }

    public var checklist: [ChecklistItem] { Self.checklist(in: text) }

    /// Fills a note record's body and projections from this document.
    public func apply(to note: inout NoteRecord) {
        let items = checklist
        note.body = save()
        note.plainText = text
        note.checklist = items
        note.checklistTotal = items.count
        note.checklistDone = items.filter(\.checked).count
    }
}
