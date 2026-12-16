import Foundation

/// What's been said while the mic is on, as one text. Apple's recognizer sends the whole
/// transcript so far each time it changes, but after a pause it starts over with only what
/// was said since: that's kept after what came before, not put in its place.
public struct DictationTranscript: Equatable, Sendable {
    /// What was said before the last pause.
    public private(set) var earlier = ""
    /// The transcript since then, as last heard.
    public private(set) var current = ""

    public init() {}

    /// Added already (the add button while listening): what the recognizer sends after that
    /// (its last word, as it finishes) is ignored, or it would come back in the emptied field.
    public private(set) var closed = false

    public var text: String { Self.join(earlier, current) }

    /// What to show now (nil: nothing, it's closed).
    @discardableResult
    public mutating func heard(_ new: String) -> String? {
        guard !closed else { return nil }
        if Self.startedOver(from: current, to: new) { earlier = text }
        current = new
        return text
    }

    /// What was said has been added: nothing more is shown from this transcript.
    public mutating func close() { closed = true }

    /// A new transcript, not the same one revised: its first word isn't the old one's, or it's
    /// two words or more shorter (a revision changes words as it goes; it doesn't drop them).
    static func startedOver(from old: String, to new: String) -> Bool {
        let o = words(old), n = words(new)
        guard o.count >= 2, let first = n.first else { return false }
        return first != o[0] || n.count <= o.count - 2
    }

    static func words(_ s: String) -> [String] {
        s.lowercased().split(whereSeparator: \.isWhitespace).map { $0.trimmingCharacters(in: .punctuationCharacters) }
    }

    static func join(_ a: String, _ b: String) -> String {
        let a = a.trimmingCharacters(in: .whitespaces), b = b.trimmingCharacters(in: .whitespaces)
        return a.isEmpty ? b : b.isEmpty ? a : a + " " + b
    }
}
