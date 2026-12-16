/// Fractional indexing: string keys that sort between their neighbours.
///
/// Same algorithm as the server (`Wx.FractionalIndex`) and checked against
/// `fixtures/fractional_index.json`. Keys compare bytewise (ASCII), which is
/// how Swift compares these strings and how Postgres compares them under `COLLATE "C"`.
public enum FractionalIndex {
    public struct InvalidKey: Error, Equatable {
        public let reason: String
    }

    static let digits = Array("0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz")
    static let smallestInteger = "A" + String(repeating: "0", count: 26)

    /// A key that sorts after `a` and before `b`. Either may be nil (no neighbour on that side).
    public static func keyBetween(_ a: String?, _ b: String?) throws -> String {
        if let a { try validate(a) }
        if let b { try validate(b) }
        if let a, let b, !(a < b) { throw InvalidKey(reason: "\(a) is not before \(b)") }

        guard let a else {
            guard let b else { return "a0" }
            let ib = try integerPart(b)
            let fb = String(b.dropFirst(ib.count))
            if ib == smallestInteger { return ib + (try midpoint("", fb)) }
            if ib < b { return ib }
            guard let decremented = decrement(ib) else { throw InvalidKey(reason: "cannot go before \(b)") }
            return decremented
        }

        guard let b else {
            let ia = try integerPart(a)
            let fa = String(a.dropFirst(ia.count))
            if let incremented = increment(ia) { return incremented }
            return ia + (try midpoint(fa, nil))
        }

        let ia = try integerPart(a)
        let fa = String(a.dropFirst(ia.count))
        let ib = try integerPart(b)
        let fb = String(b.dropFirst(ib.count))
        if ia == ib { return ia + (try midpoint(fa, fb)) }
        guard let incremented = increment(ia) else { throw InvalidKey(reason: "cannot go after \(a)") }
        if incremented < b { return incremented }
        return ia + (try midpoint(fa, nil))
    }

    /// Keys for appending after the last item of an ordered list.
    public static func keyAfter(_ a: String?) throws -> String { try keyBetween(a, nil) }

    /// Keys for prepending before the first item of an ordered list.
    public static func keyBefore(_ b: String?) throws -> String { try keyBetween(nil, b) }

    static func index(of c: Character) throws -> Int {
        guard let i = digits.firstIndex(of: c) else { throw InvalidKey(reason: "invalid digit \(c)") }
        return i
    }

    static func integerLength(_ head: Character) throws -> Int {
        guard let ascii = head.asciiValue else { throw InvalidKey(reason: "invalid head \(head)") }
        switch ascii {
        case UInt8(ascii: "a")...UInt8(ascii: "z"): return Int(ascii - UInt8(ascii: "a")) + 2
        case UInt8(ascii: "A")...UInt8(ascii: "Z"): return Int(UInt8(ascii: "Z") - ascii) + 2
        default: throw InvalidKey(reason: "invalid head \(head)")
        }
    }

    static func integerPart(_ key: String) throws -> String {
        guard let head = key.first else { throw InvalidKey(reason: "empty key") }
        let length = try integerLength(head)
        guard length <= key.count else { throw InvalidKey(reason: "invalid key \(key)") }
        return String(key.prefix(length))
    }

    static func validate(_ key: String) throws {
        if key == smallestInteger { throw InvalidKey(reason: "invalid key \(key)") }
        let i = try integerPart(key)
        for c in key { _ = try index(of: c) }
        if key.count > i.count, key.last == "0" { throw InvalidKey(reason: "trailing zero in \(key)") }
    }

    static func midpoint(_ a: String, _ b: String?) throws -> String {
        if let b, !(a < b) { throw InvalidKey(reason: "\(a) is not before \(b)") }
        if a.last == "0" || b?.last == "0" { throw InvalidKey(reason: "trailing zero") }

        if let b {
            let aChars = Array(a), bChars = Array(b)
            var n = 0
            while n < bChars.count, (n < aChars.count ? aChars[n] : "0") == bChars[n] { n += 1 }
            if n > 0 {
                return String(bChars[0..<n]) + (try midpoint(String(aChars.dropFirst(n)), String(bChars.dropFirst(n))))
            }
        }

        let digitA = try a.first.map(index(of:)) ?? 0
        let digitB = try b?.first.map(index(of:)) ?? digits.count
        if digitB - digitA > 1 {
            return String(digits[(digitA + digitB + 1) / 2])
        }
        if let b, b.count > 1 {
            return String(b.prefix(1))
        }
        return String(digits[digitA]) + (try midpoint(String(a.dropFirst()), nil))
    }

    static func increment(_ x: String) -> String? {
        let chars = Array(x)
        let head = chars[0]
        var rest = Array(chars.dropFirst())
        var i = rest.count - 1
        while i >= 0 {
            let d = (digits.firstIndex(of: rest[i]) ?? 0) + 1
            if d == digits.count {
                rest[i] = "0"
                i -= 1
            } else {
                rest[i] = digits[d]
                return String(head) + String(rest)
            }
        }
        if head == "Z" { return "a0" }
        if head == "z" { return nil }
        let next = Character(UnicodeScalar(head.asciiValue! + 1))
        if next > "a" { rest.append("0") } else { rest.removeLast() }
        return String(next) + String(rest)
    }

    static func decrement(_ x: String) -> String? {
        let chars = Array(x)
        let head = chars[0]
        var rest = Array(chars.dropFirst())
        var i = rest.count - 1
        while i >= 0 {
            let d = (digits.firstIndex(of: rest[i]) ?? 0) - 1
            if d == -1 {
                rest[i] = digits[digits.count - 1]
                i -= 1
            } else {
                rest[i] = digits[d]
                return String(head) + String(rest)
            }
        }
        if head == "a" { return "Z" + String(digits[digits.count - 1]) }
        if head == "A" { return nil }
        let previous = Character(UnicodeScalar(head.asciiValue! - 1))
        if previous < "Z" { rest.append(digits[digits.count - 1]) } else { rest.removeLast() }
        return String(previous) + String(rest)
    }
}
