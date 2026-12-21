import Foundation

/// How much of an item a shopping list wants, stored beside the name (`TaskRecord.amount`, short
/// text), so "Butter" stays one item whatever the quantity. The twin of the server's `Wx.Amounts`;
/// both pass `fixtures/amounts.json`.
public enum Amounts {
    public static let maxLength = 60

    /// Spelling => the unit as shown, and its plural ("" for pieces).
    private static let units: [String: (one: String, many: String)] = {
        let table: [(String, String, String)] = [
            ("mg", "mg", "mg"), ("g gr gramm", "g", "g"), ("kg kilo", "kg", "kg"),
            ("ml", "ml", "ml"), ("cl", "cl", "cl"), ("dl", "dl", "dl"), ("l liter", "l", "l"),
            ("tl teelöffel", "TL", "TL"), ("el esslöffel", "EL", "EL"), ("tsp", "tsp", "tsp"), ("tbsp", "tbsp", "tbsp"),
            ("prise prisen", "Prise", "Prisen"), ("pinch pinches", "pinch", "pinches"), ("bund", "Bund", "Bund"),
            ("dose dosen", "Dose", "Dosen"), ("flasche flaschen", "Flasche", "Flaschen"),
            ("pack packung packungen päckchen pck pkg", "Pack", "Pack"), ("beutel", "Beutel", "Beutel"),
            ("becher", "Becher", "Becher"), ("glas gläser", "Glas", "Gläser"), ("zehe zehen", "Zehe", "Zehen"),
            ("scheibe scheiben", "Scheibe", "Scheiben"), ("tasse tassen", "Tasse", "Tassen"),
            ("cup cups", "cup", "cups"), ("can cans", "can", "cans"), ("stück stk st x ×", "", ""),
        ]
        var result: [String: (one: String, many: String)] = [:]
        for (words, one, many) in table {
            for word in words.split(separator: " ") { result[String(word)] = (one, many) }
        }
        return result
    }()

    /// Units that convert into each other: the factor to the smallest one.
    private static let mass: [String: Double] = ["mg": 0.001, "g": 1, "kg": 1000]
    private static let volume: [String: Double] = ["ml": 1, "cl": 10, "dl": 100, "l": 1000]
    private static let fractions: [Character: Double] = ["½": 0.5, "¼": 0.25, "¾": 0.75, "⅓": 1.0 / 3, "⅔": 2.0 / 3]

    private static let number = #"(?:\d+\s*/\s*\d+|\d+(?:[.,]\d+)?|\d*\s?[½¼¾⅓⅔])"#
    private static let range = "\(number)(?:\\s*[-–]\\s*\(number))?"
    // A unit ends where the word ends ("2 Grosspackungen" has none).
    private static let unit: String = {
        let words = units.keys.sorted { $0.count > $1.count }.map(NSRegularExpression.escapedPattern(for:)).joined(separator: "|")
        return "(?:(?:\(words))(?![\\p{L}\\p{N}])\\.?)"
    }()

    private static func regex(_ pattern: String) -> NSRegularExpression {
        // The patterns are fixed: a wrong one fails every test.
        try! NSRegularExpression(pattern: pattern, options: [.caseInsensitive])
    }

    private static let leading = regex("^(?:ca\\.?\\s*)?(\(range))(?:\\s*(\(unit))\\s*|\\s+)(?=\\p{L})(.+)$")
    private static let trailing = regex("^(.*\\p{L}.*?)(?:\\s*,\\s*|\\s+)(?:ca\\.?\\s*)?(\(range))\\s*(\(unit))$")
    private static let single = regex("^(\(range))\\s*(\(unit))?$")

    private static func groups(_ regex: NSRegularExpression, _ text: String) -> [String]? {
        guard let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { return nil }
        return (0..<match.numberOfRanges).map { i in Range(match.range(at: i), in: text).map { String(text[$0]) } ?? "" }
    }

    /// A typed line taken apart: "250g Butter" and "Butter 250 g" are Butter, 250 g. A bare number
    /// counts only in front ("3 Eier"). The line itself and nil when it has no amount.
    public static func split(_ text: String) -> (name: String, amount: String?) {
        let line = text.trimmingCharacters(in: .whitespacesAndNewlines)
        // Only an amount and no name: left as typed.
        if groups(single, line) != nil { return (text, nil) }
        if let m = groups(leading, line) { return (m[3].trimmingCharacters(in: .whitespaces), show(m[1], m[2])) }
        if let m = groups(trailing, line) { return (m[1].trimmingCharacters(in: .whitespaces), show(m[2], m[3])) }
        return (text, nil)
    }

    private enum Part {
        case measured(Double, String)
        case text(String)
    }

    /// What two amounts of the same item add up to.
    public static func merge(_ old: String?, _ new: String?) -> String? {
        switch (blank(old), blank(new)) {
        case (nil, let b): return b
        case (let a, nil): return a
        case (let a?, let b?):
            var result: [Part] = []
            for part in parts(a) + parts(b) { add(part, to: &result) }
            return String(result.map(print).joined(separator: " + ").prefix(maxLength))
        }
    }

    private static func blank(_ text: String?) -> String? {
        let trimmed = text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? nil : trimmed
    }

    private static func parts(_ amount: String) -> [Part] {
        amount.components(separatedBy: " + ").map { part in
            if let m = groups(single, part), let value = value(m[1]) { return .measured(value, unitName(m[2])) }
            return .text(part)
        }
    }

    private static func family(_ unit: String) -> String { mass[unit] != nil ? "mass" : volume[unit] != nil ? "volume" : "=" + unit }

    /// Summed with the first part of the same kind, else at the end.
    private static func add(_ part: Part, to parts: inout [Part]) {
        guard case .measured(let b, let v) = part else { parts.append(part); return }
        for (i, existing) in parts.enumerated() {
            guard case .measured(let a, let u) = existing, family(u) == family(v) else { continue }
            if u == v && u != "g" && u != "ml" {
                parts[i] = .measured(a + b, u)
            } else {
                let isMass = mass[u] != nil
                let table = isMass ? mass : volume
                let total = a * table[u]! + b * table[v]!
                parts[i] = total >= 1000 ? .measured(total / 1000, isMass ? "kg" : "l") : .measured(total, isMass ? "g" : "ml")
            }
            return
        }
        parts.append(part)
    }

    private static func unitName(_ word: String) -> String {
        var key = word.lowercased()
        while key.hasSuffix(".") { key.removeLast() }
        return units[key]?.one ?? ""
    }

    private static func print(_ part: Part) -> String {
        switch part {
        case .text(let text): return text
        case .measured(let value, let unit):
            let many = units.values.first { $0.one == unit }?.many ?? unit
            return "\(format(value)) \(value > 1 ? many : unit)".trimmingCharacters(in: .whitespaces)
        }
    }

    /// One amount, spelled the same way however it was typed.
    private static func show(_ number: String, _ word: String) -> String {
        let unit = unitName(word)
        if let value = value(number) { return print(.measured(value, unit)) }
        let ends = number.split(whereSeparator: { $0 == "-" || $0 == "–" }).map { format(value(String($0)) ?? 0) }
        return "\(ends.joined(separator: " - ")) \(unit)".trimmingCharacters(in: .whitespaces)
    }

    /// Nil for a range or anything else that isn't one number.
    private static func value(_ text: String) -> Double? {
        let text = text.trimmingCharacters(in: .whitespaces)
        if let last = text.last, let fraction = fractions[last] {
            let whole = text.dropLast().trimmingCharacters(in: .whitespaces)
            if whole.isEmpty { return fraction }
            return Double(whole).map { $0 + fraction }
        }
        let halves = text.split(separator: "/", omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
        if halves.count == 2 {
            guard let a = Double(halves[0]), let b = Double(halves[1]), b != 0 else { return nil }
            return a / b
        }
        return Double(text.replacingOccurrences(of: ",", with: "."))
    }

    /// At most two decimals, none that say nothing: 2, 0.75, 1.5.
    private static func format(_ value: Double) -> String {
        var text = String(format: "%.2f", locale: Locale(identifier: "en_US_POSIX"), value)
        while text.hasSuffix("0") { text.removeLast() }
        if text.hasSuffix(".") { text.removeLast() }
        return text
    }
}
