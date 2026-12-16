/// Property-level three-way merge.
///
/// For each editable field: if my value differs from the base, I changed it,
/// so mine wins (even when the server also changed it). Otherwise take theirs.
/// Fields that aren't editable always come from the server.
public enum Merge {
    public static func threeWay(
        base: [String: JSONValue]?,
        mine: [String: JSONValue],
        theirs: [String: JSONValue],
        editable fields: [String]
    ) -> [String: JSONValue] {
        var result = theirs
        for field in fields {
            let mineValue = mine[field] ?? .null
            // With no base we can't tell what I changed; keep all of mine.
            let baseValue = base.map { $0[field] ?? .null }
            if baseValue == nil || mineValue != baseValue {
                result[field] = mineValue
            }
        }
        return result
    }
}
