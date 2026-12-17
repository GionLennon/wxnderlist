import Foundation

/// The aisles of a shopping list: ten fixed ones in the order you walk through a shop, and the aisle a new
/// item belongs in, found from its name by a list of words (Swiss ones included). The twin of the server's
/// `Wx.Aisles`: both must give the same answers for `fixtures/aisles.json`.
///
/// The aisle is stored on the item (`TaskRecord.aisle`), set once when the item is made; moving it to
/// another aisle sets it again and sticks. What isn't known goes to "other".
public enum Aisles {
    /// `(id, label)` in walking order.
    public static let all: [(id: String, label: String)] = [
        ("produce", String(localized: "Produce")), ("bakery", String(localized: "Bakery")), ("dairy", String(localized: "Dairy & eggs")),
        ("meat", String(localized: "Meat & fish")), ("frozen", String(localized: "Frozen")), ("pantry", String(localized: "Pantry")), ("drinks", String(localized: "Drinks")),
        ("household", String(localized: "Household")), ("personal", String(localized: "Personal care")), ("other", String(localized: "Other")),
    ]

    public static var ids: [String] { all.map(\.id) }
    public static func isValid(_ id: String?) -> Bool { id.map { ids.contains($0) } ?? false }
    public static func label(_ id: String?) -> String { all.first { $0.id == id }?.label ?? String(localized: "Other") }
    /// Walking order (the last, "other", for what isn't an aisle).
    public static func rank(_ id: String?) -> Int { all.firstIndex { $0.id == id } ?? all.count - 1 }

    /// The aisle of a stored value: itself when it is one, else the name's guess, else "other" (an item made
    /// before the list was a shopping list, or by an older app).
    public static func shown(_ stored: String?, title: String) -> String {
        isValid(stored) ? stored! : (guess(title) ?? "other")
    }

    // MARK: Names

    /// A name's comparison key: case, accents, runs of spaces and one full stop at the end ignored
    /// ("Milch", " milch. ", "MILCH" and "Mılch" alike). The server's `Wx.Reuse.key`.
    public static func key(_ title: String) -> String {
        var s = String(String.UnicodeScalarView(title.decomposedStringWithCanonicalMapping.unicodeScalars
            .filter { $0.properties.generalCategory != .nonspacingMark })).lowercased()
        s = s.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        if s.hasSuffix(".") { s.removeLast() }
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Umlauts spelled out, as typed on a keyboard without them ("Rüebli" → "Ruebli").
    static func spelled(_ text: String) -> String {
        text.replacingOccurrences(of: "ä", with: "ae").replacingOccurrences(of: "Ä", with: "ae")
            .replacingOccurrences(of: "ö", with: "oe").replacingOccurrences(of: "Ö", with: "oe")
            .replacingOccurrences(of: "ü", with: "ue").replacingOccurrences(of: "Ü", with: "ue")
    }

    /// Both spellings of a word are looked up: accents dropped, and the umlaut spelled out.
    static func forms(_ word: String) -> [String] {
        let a = key(word), b = key(spelled(word))
        return a == b ? [a] : [a, b]
    }

    // MARK: Guessing

    private static let endings = ["", "n", "en", "e", "s", "er", "es"]
    private static let noise: Set<String> = ["bio", "frisch", "frische", "frischer", "grosse", "grosser", "kleine", "kleiner"]

    /// Whole names by form. Later words win a clash, aisles in the server's order.
    private static let nameIndex: [String: String] = {
        var map: [String: String] = [:]
        for (aisle, words) in names {
            for word in words { for form in forms(word.replacingOccurrences(of: "_", with: " ")) { map[form] = aisle } }
        }
        return map
    }()

    /// Heads of compounds, longest first (a stable sort: equal lengths stay in the list's order).
    private static let headIndex: [(form: String, aisle: String)] = {
        var all: [(form: String, aisle: String)] = []
        for (aisle, heads) in heads { for head in heads { for form in forms(head) { all.append((form, aisle)) } } }
        return all.enumerated().sorted { a, b in
            a.element.form.count != b.element.form.count ? a.element.form.count > b.element.form.count : a.offset < b.offset
        }.map(\.element)
    }()

    private static func words(_ text: String) -> [String] {
        let keep = CharacterSet.letters.union(.decimalDigits)
        return key(text).split(whereSeparator: { !$0.unicodeScalars.allSatisfy(keep.contains) }).map(String.init)
            .filter { !noise.contains($0) }
    }

    private static func lookup(_ phrase: String) -> String? {
        for e in endings {
            if e.isEmpty {
                if let a = nameIndex[phrase] { return a }
            } else if phrase.hasSuffix(e), phrase.count > e.count + 2, let a = nameIndex[String(phrase.dropLast(e.count))] {
                return a
            }
        }
        return nil
    }

    /// Whole names first: three, two, then one word in a row, with their endings.
    private static func whole(_ words: [String]) -> String? {
        for n in stride(from: 3, through: 1, by: -1) where words.count >= n {
            for start in 0...(words.count - n) {
                if let a = lookup(words[start..<start + n].joined(separator: " ")) { return a }
            }
        }
        return nil
    }

    /// Then the end of a compound word ("Kaffeerahm" ends in "rahm").
    private static func compound(_ words: [String]) -> String? {
        for word in words {
            for (head, aisle) in headIndex where word.count > head.count + 1 && word.hasSuffix(head) { return aisle }
        }
        return nil
    }

    /// The aisle a name suggests, or nil.
    public static func guess(_ title: String) -> String? {
        // Typed with umlauts or spelled out, with or without accents: both readings are tried.
        var readings: [[String]] = []
        for text in [title, spelled(title)] { let w = words(text); if !readings.contains(w) { readings.append(w) } }
        for r in readings { if let a = whole(r) { return a } }
        for r in readings { if let a = compound(r) { return a } }
        return nil
    }
}
