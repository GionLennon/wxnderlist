import Foundation

/// The icons and colours a list or folder can have. The data (`all`, `colorKeys`, `categories`) is
/// written by bin/gen-list-icons from Lucide into ListIconData.swift and fixtures/list-icons.json,
/// which `Wx.ListIcons` on the server reads too. An icon or colour is stored as its key; nil is none.
/// Each icon has English and German words, and `search` looks in both at once.
public enum ListIcons {
    /// One icon: a name, its category, search words in English and German, and its outline on Lucide's
    /// 24-unit grid (y down; only M, L, C and Z; drawn with a 2-unit round stroke and no fill).
    public struct Icon: Equatable, Sendable {
        public let name: String
        public let category: String
        public let keywords: [String]
        public let titleDE: String
        public let keywordsDE: [String]
        public let path: String

        /// "banana", "lamp-floor" → "Banana", "Lamp floor".
        public var titleEN: String {
            let t = name.replacingOccurrences(of: "-", with: " ")
            return t.prefix(1).uppercased() + t.dropFirst()
        }

        /// The name in the language the app is shown in.
        public var title: String { ListIcons.german ? titleDE : titleEN }

        /// The words search matches, with how much each kind counts.
        fileprivate var fields: [(words: [String], weight: Double)] {
            [(Search.words(titleEN), 1.0), (Search.words(titleDE), 1.0),
             (keywords.flatMap(Search.words), 0.8), (keywordsDE.flatMap(Search.words), 0.8),
             (Search.words(name), 1.0)]
        }
    }

    /// The app is shown in German (the language the app uses, which can differ from the device's).
    public static var german: Bool { (Bundle.main.preferredLocalizations.first ?? "en") == "de" }

    public static func icon(named name: String?) -> Icon? {
        guard let name else { return nil }
        return byName[name]
    }

    public static func hex(forColor key: String?) -> String? {
        guard let key else { return nil }
        return colorKeys.first { $0.key == key }?.hex
    }

    /// A colour's name in the language the app is shown in.
    public static func colorName(_ key: String) -> String {
        german ? (colorKeys.first { $0.key == key }?.de ?? key.capitalized) : key.capitalized
    }

    public static func isValid(icon name: String?) -> Bool { name == nil || byName[name!] != nil }
    public static func isValid(color key: String?) -> Bool { key == nil || hex(forColor: key) != nil }

    /// The icons that fit `query`, best first. Every word typed has to match something about the icon,
    /// in English or German: its name, a search word, or its category. A word matches whole, as the
    /// start of a word, inside a word, or with a slip: a missing, extra, wrong or swapped letter (one
    /// for a word of 4 to 7 letters, two for longer ones). Capitals, accents and ä/ae, ö/oe, ü/ue
    /// don't matter. An empty query gives all of them in their order.
    /// The cases are in fixtures/list-icon-search.json.
    public static func search(_ query: String) -> [Icon] {
        let typed = Search.words(query)
        guard !typed.isEmpty else { return all }
        let categoryWords = Dictionary(uniqueKeysWithValues: categories.map { ($0.en, Search.words($0.en) + Search.words($0.de)) })
        var scored: [(icon: Icon, score: Double, order: Int)] = []
        for (order, icon) in all.enumerated() {
            var total = 0.0
            var ok = true
            for word in typed {
                var best = 0.0
                for field in icon.fields {
                    for candidate in field.words { best = max(best, Search.score(word, candidate) * field.weight) }
                }
                for candidate in categoryWords[icon.category] ?? [] { best = max(best, Search.score(word, candidate) * 0.5) }
                if best == 0 { ok = false; break }
                total += best
            }
            if ok { scored.append((icon, total, order)) }
        }
        return scored.sorted { $0.score != $1.score ? $0.score > $1.score : $0.order < $1.order }.map(\.icon)
    }

    private static let byName: [String: Icon] = Dictionary(all.map { ($0.name, $0) }, uniquingKeysWith: { a, _ in a })

    enum Search {
        /// Lower case, without accents, ä/ö/ü written ae/oe/ue folded to a/o/u, ß as ss; split at anything
        /// that isn't a letter or digit.
        static func words(_ text: String) -> [String] {
            fold(text).split { !$0.isLetter && !$0.isNumber }.map(String.init)
        }

        static func fold(_ text: String) -> String {
            var s = text.lowercased().replacingOccurrences(of: "ß", with: "ss")
            s = s.folding(options: [.diacriticInsensitive], locale: nil)
            for (digraph, letter) in [("ae", "a"), ("oe", "o"), ("ue", "u")] { s = s.replacingOccurrences(of: digraph, with: letter) }
            return s
        }

        /// How well the typed `word` fits a `candidate` word: 0 for not at all.
        static func score(_ word: String, _ candidate: String) -> Double {
            if word == candidate { return 100 }
            if candidate.hasPrefix(word) { return 80 - min(Double(candidate.count - word.count), 20) * 0.5 }
            if word.count >= 3, candidate.contains(word) { return 50 }
            // A slip: only for words of 4 letters or more, and the first letter has to be right.
            guard word.count >= 4, let a = word.first, a == candidate.first else { return 0 }
            let allowed = word.count >= 8 ? 2 : 1
            // The whole word, or the start of a longer one ("bananna" for "banana", "bana" for "bananas").
            let whole = distance(word, candidate, limit: allowed)
            let start = candidate.count > word.count ? distance(word, String(candidate.prefix(word.count)), limit: allowed) : nil
            let d = min(whole ?? .max, start ?? .max)
            return d <= allowed ? 30 - Double(d) * 5 : 0
        }

        /// The edit distance between `a` and `b` (a letter added, dropped, changed, or two swapped),
        /// or nil when it is more than `limit`.
        static func distance(_ a: String, _ b: String, limit: Int) -> Int? {
            let x = Array(a), y = Array(b)
            if abs(x.count - y.count) > limit { return nil }
            var rows = [[Int]](repeating: [Int](repeating: 0, count: y.count + 1), count: x.count + 1)
            for i in 0...x.count { rows[i][0] = i }
            for j in 0...y.count { rows[0][j] = j }
            if x.isEmpty || y.isEmpty { return max(x.count, y.count) <= limit ? max(x.count, y.count) : nil }
            for i in 1...x.count {
                for j in 1...y.count {
                    let cost = x[i - 1] == y[j - 1] ? 0 : 1
                    rows[i][j] = min(rows[i - 1][j] + 1, rows[i][j - 1] + 1, rows[i - 1][j - 1] + cost)
                    if i > 1, j > 1, x[i - 1] == y[j - 2], x[i - 2] == y[j - 1] { rows[i][j] = min(rows[i][j], rows[i - 2][j - 2] + 1) }
                }
            }
            let d = rows[x.count][y.count]
            return d <= limit ? d : nil
        }
    }
}
