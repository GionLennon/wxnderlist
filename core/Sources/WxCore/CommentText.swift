import Foundation

/// How a comment's text is drawn: links and a little inline Markdown, nothing
/// block-level (a comment's new lines stay as typed). The same rule as the
/// web's Wx.CommentText, both checked against fixtures/comment_text.json.
///
/// - Bare addresses (http://, https://, wx:// and wxnderlist:// (a to-do's or list's
///   link, opened by the apps), and www. which opens as https) are links, without the punctuation after them (a `)` stays only when it
///   closes a `(` inside the address, as in Wikipedia's).
/// - `[text](address)` is a link when the address is http, https, mailto, wx or wxnderlist;
///   anything else stays as typed. The text may be bold, italic or code.
/// - `**bold**`, `*italic*`, `_italic_` (never inside a word, so snake_case
///   and 2*3*4 stay), and `` `code` `` (nothing inside is read).
/// - A mark is closed on its own line or not at all; whatever isn't closed
///   stays as typed. @mentions are plain text.
///
/// The spans' text joined is what shows (`plain`): no character is lost or
/// moved, only the marks that were read.
public enum CommentText {
    public struct Span: Equatable, Hashable, Sendable {
        public var text: String
        public var bold = false
        public var italic = false
        public var code = false
        /// The address it opens (www. addresses with https:// in front).
        public var link: String?

        public init(text: String, bold: Bool = false, italic: Bool = false, code: Bool = false, link: String? = nil) {
            self.text = text; self.bold = bold; self.italic = italic; self.code = code; self.link = link
        }

        func sameStyle(_ other: Span) -> Bool {
            bold == other.bold && italic == other.italic && code == other.code && link == other.link
        }
    }

    public static func spans(_ text: String) -> [Span] {
        var out: [Span] = []
        inline(Array(text), style: Span(text: ""), links: true, into: &out)
        return out
    }

    /// What shows, without the marks: the one-line summaries draw this.
    public static func plain(_ text: String) -> String {
        spans(text).map(\.text).joined()
    }

    #if canImport(Darwin)
    /// The comment for SwiftUI's Text (and AppKit, through NSAttributedString): links as
    /// `.link`, bold, italic and code as their inline presentation intents.
    public static func attributed(_ text: String) -> AttributedString {
        var result = AttributedString()
        for span in spans(text) {
            var part = AttributedString(span.text)
            var intent: InlinePresentationIntent = []
            if span.bold { intent.insert(.stronglyEmphasized) }
            if span.italic { intent.insert(.emphasized) }
            if span.code { intent.insert(.code) }
            if !intent.isEmpty { part.inlinePresentationIntent = intent }
            if let link = span.link, let url = URL(string: link) { part.link = url }
            result += part
        }
        return result
    }
    #endif

    // MARK: Reading

    static func inline(_ c: [Character], style: Span, links: Bool, into out: inout [Span]) {
        func emit(_ s: String, _ style: Span) {
            guard !s.isEmpty else { return }
            if let last = out.last, last.sameStyle(style) { out[out.count - 1].text += s; return }
            var span = style; span.text = s; out.append(span)
        }
        func at(_ k: Int) -> Character? { k >= 0 && k < c.count ? c[k] : nil }
        func isWord(_ k: Int) -> Bool { at(k).map { $0.isLetter || $0.isNumber } ?? false }
        func isSpace(_ k: Int) -> Bool { at(k)?.isWhitespace ?? false }
        /// The first `mark` from `start` on the same line that `valid` accepts.
        func closer(_ mark: [Character], from start: Int, _ valid: (Int) -> Bool) -> Int? {
            var k = start
            while k + mark.count <= c.count, !c[k].isNewline {
                if Array(c[k..<(k + mark.count)]) == mark, valid(k) { return k }
                k += 1
            }
            return nil
        }

        var plain = ""
        func flush() { emit(plain, style); plain = "" }
        var i = 0
        while i < c.count {
            let ch = c[i]
            // `code`: nothing inside is read.
            if ch == "`", let end = closer(["`"], from: i + 1, { $0 > i + 1 }) {
                flush()
                var s = style; s.code = true
                emit(String(c[(i + 1)..<end]), s)
                i = end + 1; continue
            }
            // **bold**
            if ch == "*", at(i + 1) == "*", at(i + 2) != nil, !isSpace(i + 2),
               let end = closer(["*", "*"], from: i + 2, { $0 > i + 2 && !isSpace($0 - 1) }) {
                flush()
                var s = style; s.bold = true
                inline(Array(c[(i + 2)..<end]), style: s, links: links, into: &out)
                i = end + 2; continue
            }
            // *italic* or _italic_, never inside a word (nor a run of marks, as in __init__).
            if ch == "*" || ch == "_", let next = at(i + 1), next != ch, !next.isWhitespace, !isWord(i - 1), at(i - 1) != ch,
               let end = closer([ch], from: i + 2, { e in !isSpace(e - 1) && c[e - 1] != ch && !isWord(e + 1) && at(e + 1) != ch }) {
                flush()
                var s = style; s.italic = true
                inline(Array(c[(i + 1)..<end]), style: s, links: links, into: &out)
                i = end + 1; continue
            }
            // [text](address)
            if links, ch == "[", let (url, close, next) = labelled(c, i) {
                flush()
                var s = style; s.link = url
                inline(Array(c[(i + 1)..<close]), style: s, links: false, into: &out)
                i = next; continue
            }
            // A bare address (not the end of a word, a name or another address).
            if links, !isWord(i - 1), !"./@".contains(at(i - 1) ?? " "), let (url, end) = bare(c, i) {
                flush()
                var s = style; s.link = url
                emit(String(c[i..<end]), s)
                i = end; continue
            }
            plain.append(ch)
            i += 1
        }
        flush()
    }

    /// `[text](address)` at `i`: its address, where the text ends (the `]`), and what follows the `)`.
    static func labelled(_ c: [Character], _ i: Int) -> (String, Int, Int)? {
        var close = i + 1
        while close < c.count, c[close] != "]", !c[close].isNewline { close += 1 }
        guard close < c.count, c[close] == "]", close > i + 1, close + 1 < c.count, c[close + 1] == "(" else { return nil }
        // The address runs to the `)` that closes the `(` (parentheses inside it may pair up).
        var k = close + 2, depth = 0
        while k < c.count, !c[k].isWhitespace {
            if c[k] == "(" { depth += 1 } else if c[k] == ")" { if depth == 0 { break }; depth -= 1 }
            k += 1
        }
        guard k < c.count, c[k] == ")", k > close + 2 else { return nil }
        let url = String(c[(close + 2)..<k])
        return isSafe(url) ? (url, close, k + 1) : nil
    }

    /// A bare address at `i`: what it opens and where it ends.
    static func bare(_ c: [Character], _ i: Int) -> (String, Int)? {
        let head = String(c[i..<min(c.count, i + 13)]).lowercased()
        guard let prefix = ["https://", "http://", "wxnderlist://", "wx://", "www."].first(where: { head.hasPrefix($0) })?.count else { return nil }
        var end = i
        while end < c.count, !c[end].isWhitespace { end += 1 }
        func count(_ ch: Character) -> Int { c[i..<end].filter { $0 == ch }.count }
        while end > i {
            let last = c[end - 1]
            if ".,;:!?\"'".contains(last) || (last == ")" && count(")") > count("(")) || (last == "]" && count("]") > count("[")) {
                end -= 1
            } else {
                break
            }
        }
        guard end - i > prefix else { return nil }
        let written = String(c[i..<end])
        return (prefix == 4 ? "https://" + written : written, end)
    }

    static func isSafe(_ url: String) -> Bool {
        let lower = url.lowercased()
        return ["http://", "https://", "mailto:", "wx://", "wxnderlist://"].contains { lower.hasPrefix($0) }
    }
}
