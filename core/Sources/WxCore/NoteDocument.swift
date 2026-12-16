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

    // MARK: Live editing

    public var heads: Set<ChangeHash> { doc.heads() }

    /// Changes made since `heads`, to send to other open copies.
    public func changes(since heads: Set<ChangeHash>) throws -> Data {
        try doc.encodeChangesSince(heads: heads)
    }

    public func apply(changes: Data) throws {
        try doc.applyEncodedChanges(encoded: changes)
    }

    // MARK: Checklists

    static var checklistLine: Regex<(Substring, Substring, Substring)> { /^\s*[-*] \[( |x|X)\] (.*)$/ }

    public static func checklist(in text: String) -> [ChecklistItem] {
        text.split(separator: "\n", omittingEmptySubsequences: false).compactMap { line in
            guard let match = String(line).wholeMatch(of: checklistLine) else { return nil }
            return ChecklistItem(text: String(match.output.2), checked: match.output.1 != " ")
        }
    }

    public var checklist: [ChecklistItem] { Self.checklist(in: text) }

    /// Checks or unchecks the nth checklist item (0-based).
    public func setChecked(_ index: Int, _ checked: Bool) throws {
        var seen = 0
        var lines = text.components(separatedBy: "\n")
        for (i, line) in lines.enumerated() where line.wholeMatch(of: Self.checklistLine) != nil {
            if seen == index {
                lines[i] = line.replacingOccurrences(of: checked ? "[ ]" : "[x]", with: checked ? "[x]" : "[ ]", options: [], range: line.range(of: checked ? "[ ]" : "[x]", options: .caseInsensitive))
                try setText(lines.joined(separator: "\n"))
                return
            }
            seen += 1
        }
        throw SyncEngine.EngineError.notFound("checklist item \(index + 1)")
    }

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
