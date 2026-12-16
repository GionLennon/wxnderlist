import Foundation

/// Why a find-and-replace on a page wrote nothing (`wx page replace`, the
/// replace_in_page tool). The server says the same (`Wx.PageBlocks.replace/3`).
public enum PageReplaceError: Error, Equatable, CustomStringConvertible {
    /// Nothing to look for.
    case empty
    /// The text matched `count` times (0, or more than once).
    case matches(old: String, count: Int)
    /// The one match runs from one block into another.
    case spansBlocks(old: String)

    /// The fixtures' name for it (fixtures/pages.json, `replaces`).
    public var reason: String {
        switch self {
        case .empty: "empty"
        case .matches(_, 0): "not_found"
        case .matches: "several"
        case .spansBlocks: "spans_blocks"
        }
    }

    public var description: String {
        switch self {
        case .empty:
            "Nothing to replace: the text to find is empty."
        case .matches(let old, 0):
            "\"\(old)\" isn't on the page (it matched 0 times). Give the words exactly as written, without Markdown before a line (# , - , > )."
        case .matches(let old, let count):
            "\"\(old)\" is on the page \(count) times; give more of the words around it so it matches once."
        case .spansBlocks(let old):
            "\"\(old)\" runs from one block of the page into the next (a heading and the line after it, say). Replace in each block on its own."
        }
    }
}

extension PageText {
    /// The edits that replace `old` with `new` on a page, when `old` is in
    /// its writing exactly once (counting matches that overlap). The page's
    /// writing is its text blocks' text, with a newline between blocks; a
    /// match inside one block (it may hold several lines) is a `set_text` on
    /// that block. Marks around it move with their text; a mark that covered
    /// all of `old` covers all of `new`. An empty `new` deletes `old` (the
    /// block stays, even if empty). A match from one block into another is
    /// refused: removing a text block joins the text blocks around it, so
    /// there's no clean edit for it.
    public static func replacing(_ old: String, with new: String, in blocks: [PageBlock]) throws(PageReplaceError) -> [PageEdit] {
        let needle = Array(old.unicodeScalars)
        guard !needle.isEmpty else { throw .empty }
        let texts = blocks.filter(\.isText)
        var haystack: [Unicode.Scalar] = []
        var starts: [Int] = []  // where each text block starts in `haystack`
        for (i, block) in texts.enumerated() {
            if i > 0 { haystack.append("\n") }
            starts.append(haystack.count)
            haystack += (block.text ?? "").unicodeScalars
        }
        var found: [Int] = []
        if haystack.count >= needle.count {
            for at in 0...(haystack.count - needle.count) where haystack[at] == needle[0] && Array(haystack[at..<(at + needle.count)]) == needle {
                found.append(at)
            }
        }
        guard found.count == 1, let at = found.first else { throw .matches(old: old, count: found.count) }
        let i = starts.lastIndex { $0 <= at }!
        let block = texts[i]
        let text = Array((block.text ?? "").unicodeScalars)
        let start = at - starts[i], end = start + needle.count
        guard end <= text.count else { throw .spansBlocks(old: old) }
        var scalars = String.UnicodeScalarView()
        scalars.append(contentsOf: text[..<start])
        scalars.append(contentsOf: new.unicodeScalars)
        scalars.append(contentsOf: text[end...])
        var edits: [PageEdit] = [.setText(block: block.id, text: String(scalars))]
        let length = new.unicodeScalars.count
        if length > 0 {
            for name in Set(block.allMarks.filter { $0.start <= start && $0.end >= end }.map(\.name)).sorted(by: { $0.rawValue < $1.rawValue }) {
                edits.append(.mark(block: block.id, name: name, start: start, end: start + length, on: true))
            }
        }
        return edits
    }
}
