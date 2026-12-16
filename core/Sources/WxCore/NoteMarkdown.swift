import Foundation

/// How a note's Markdown is drawn when you're not editing it: one block per
/// line, with bold, italic, code and links inside. The rule is shared with the
/// web (Wx.NoteMarkdown) through fixtures/note_markdown.json.
public enum NoteMarkdown {
    public struct Span: Equatable, Sendable {
        public var text: String
        public var bold = false
        public var italic = false
        public var code = false
        public var link: String?

        public init(text: String, bold: Bool = false, italic: Bool = false, code: Bool = false, link: String? = nil) {
            self.text = text; self.bold = bold; self.italic = italic; self.code = code; self.link = link
        }

        func sameStyle(_ other: Span) -> Bool {
            bold == other.bold && italic == other.italic && code == other.code && link == other.link
        }
    }

    public enum Kind: String, Sendable { case heading, check, bullet, number, quote, code, paragraph, blank }

    public struct Block: Equatable, Sendable {
        public var kind: Kind
        /// The 0-based line it starts on (a tap on a box checks this line).
        public var line: Int
        public var indent = 0
        /// Headings: 1 to 3.
        public var level = 0
        /// Checklist items.
        public var checked = false
        /// Numbered items: the number as typed.
        public var number = ""
        public var spans: [Span] = []
    }

    // MARK: Blocks

    public static func blocks(_ text: String) -> [Block] {
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false).map { line in
            line.hasSuffix("\r") ? String(line.dropLast()) : String(line)
        }
        var blocks: [Block] = []
        var i = 0
        while i < lines.count {
            let raw = lines[i]
            let stripped = String(raw.drop(while: { $0 == " " || $0 == "\t" }))
            let indent = raw.prefix(while: { $0 == " " || $0 == "\t" }).reduce(0) { $0 + ($1 == "\t" ? 2 : 1) } / 2

            if stripped.hasPrefix("```") {
                var body: [String] = []
                var j = i + 1
                while j < lines.count, !lines[j].drop(while: { $0 == " " || $0 == "\t" }).hasPrefix("```") {
                    body.append(lines[j]); j += 1
                }
                blocks.append(Block(kind: .code, line: i, spans: [Span(text: body.joined(separator: "\n"), code: true)]))
                i = j + 1
                continue
            }
            if stripped.isEmpty {
                if let last = blocks.last, last.kind != .blank { blocks.append(Block(kind: .blank, line: i)) }
                i += 1
                continue
            }

            var block = Block(kind: .paragraph, line: i, indent: indent)
            var content = stripped
            if let m = stripped.wholeMatch(of: #/(#+) (.*)/#) {
                block.kind = .heading; block.level = min(3, m.output.1.count); content = String(m.output.2)
            } else if let m = stripped.wholeMatch(of: #/[-*] \[([ xX])\] (.*)/#) {
                block.kind = .check; block.checked = m.output.1 != " "; content = String(m.output.2)
            } else if let m = stripped.wholeMatch(of: #/[-*+] (.*)/#) {
                block.kind = .bullet; content = String(m.output.1)
            } else if let m = stripped.wholeMatch(of: #/(\d+)[.)] (.*)/#) {
                block.kind = .number; block.number = String(m.output.1); content = String(m.output.2)
            } else if let m = stripped.wholeMatch(of: #/>[ \t]?(.*)/#) {
                block.kind = .quote; content = String(m.output.1)
            }
            block.spans = spans(content)
            blocks.append(block)
            i += 1
        }
        if blocks.last?.kind == .blank { blocks.removeLast() }
        return blocks
    }

    /// Checks or unchecks the checklist item on `line` (nothing else changes).
    public static func toggle(_ text: String, line: Int) -> String {
        var lines = text.components(separatedBy: "\n")
        guard lines.indices.contains(line), let m = lines[line].firstMatch(of: #/^[ \t]*[-*] \[([ xX])\] /#) else { return text }
        let box = m.output.1
        lines[line].replaceSubrange(box.startIndex..<box.endIndex, with: box == " " ? "x" : " ")
        return lines.joined(separator: "\n")
    }

    // MARK: Inline

    public static func spans(_ text: String) -> [Span] {
        var out: [Span] = []
        inline(Array(text), base: Span(text: ""), into: &out)
        return out
    }

    static func inline(_ c: [Character], base: Span, into out: inout [Span]) {
        func emit(_ s: String, _ style: Span) {
            guard !s.isEmpty else { return }
            if let last = out.last, last.sameStyle(style) { out[out.count - 1].text += s; return }
            var span = style; span.text = s; out.append(span)
        }
        func find(_ target: [Character], from start: Int) -> Int? {
            var k = start
            while k + target.count <= c.count {
                if Array(c[k..<(k + target.count)]) == target { return k }
                k += 1
            }
            return nil
        }
        func isWord(_ k: Int) -> Bool { k >= 0 && k < c.count && (c[k].isLetter || c[k].isNumber) }

        var plain = ""
        var i = 0
        func flush() { emit(plain, base); plain = "" }
        while i < c.count {
            let ch = c[i]
            // `code`
            if ch == "`", let end = find(["`"], from: i + 1), end > i + 1 {
                flush()
                var style = base; style.code = true
                emit(String(c[(i + 1)..<end]), style)
                i = end + 1; continue
            }
            // **bold**
            if ch == "*", i + 1 < c.count, c[i + 1] == "*", let end = find(["*", "*"], from: i + 2), end > i + 2 {
                flush()
                var style = base; style.bold = true
                inline(Array(c[(i + 2)..<end]), base: style, into: &out)
                i = end + 2; continue
            }
            // *italic* or _italic_ (an underscore inside a word is just an underscore)
            if ch == "*" || ch == "_", i + 1 < c.count, !c[i + 1].isWhitespace, !(ch == "_" && isWord(i - 1)),
               let end = find([ch], from: i + 1), end > i + 1, !c[end - 1].isWhitespace, !(ch == "_" && isWord(end + 1)) {
                flush()
                var style = base; style.italic = true
                inline(Array(c[(i + 1)..<end]), base: style, into: &out)
                i = end + 1; continue
            }
            // [label](address)
            if ch == "[", let close = find(["]"], from: i + 1), close > i + 1, close + 1 < c.count, c[close + 1] == "(",
               let paren = find([")"], from: close + 2) {
                let url = String(c[(close + 2)..<paren])
                if isSafe(url), !url.contains(where: \.isWhitespace) {
                    flush()
                    var style = base; style.link = url
                    emit(String(c[(i + 1)..<close]), style)
                    i = paren + 1; continue
                }
            }
            // A bare http(s) address, without the punctuation after it.
            if ch == "h", !isWord(i - 1) {
                let rest = String(c[i...])
                if rest.hasPrefix("http://") || rest.hasPrefix("https://") {
                    var end = i
                    while end < c.count, !c[end].isWhitespace { end += 1 }
                    while end > i, ".,;:!?)\"'".contains(c[end - 1]) { end -= 1 }
                    let url = String(c[i..<end])
                    if !url.hasSuffix("://") {
                        flush()
                        var style = base; style.link = url
                        emit(url, style)
                        i = end; continue
                    }
                }
            }
            plain.append(ch)
            i += 1
        }
        flush()
    }

    static func isSafe(_ url: String) -> Bool {
        let lower = url.lowercased()
        return lower.hasPrefix("http://") || lower.hasPrefix("https://") || lower.hasPrefix("mailto:")
    }
}
