/// Naming something in place (a list's title above its to-dos, a sidebar row): session state
/// taken when editing begins, so what's typed can only ever rename the thing the field was
/// opened for, by id, whatever is selected or drawn by the time editing ends.
public struct NameEdit: Equatable, Sendable {
    /// What's being named (a list's id, or a sidebar row's).
    public let id: String
    /// Its name when editing began.
    public let original: String

    public init(id: String, original: String) {
        self.id = id
        self.original = original
    }

    /// The name to write to `id` when editing ends: nil when cancelled (Esc), emptied, or unchanged
    /// (an untouched field never writes back a name that may have changed elsewhere meanwhile).
    public func rename(to typed: String, cancelled: Bool = false) -> String? {
        guard !cancelled else { return nil }
        let name = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty || name == original ? nil : name
    }

    /// Whether this edit still belongs where it's drawn: once another thing is shown
    /// (the selection moved), the field must stop editing, finishing this edit first.
    public func belongs(to shown: String?) -> Bool { shown == id }
}
