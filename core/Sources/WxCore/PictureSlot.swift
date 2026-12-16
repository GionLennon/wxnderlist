/// One avatar's picture: which one it shows (a storage key, or nil for the initials) and
/// whether that one has loaded. A reused view (a table row) goes through many people:
/// the key and "loaded" change together, so a picture drawn earlier can't stand in for
/// the next one, and one that loads late for someone else isn't drawn.
public struct PictureSlot: Sendable, Equatable {
    public private(set) var key: String?
    public private(set) var loaded = false

    public init() {}

    /// Shows `key` now (nil: none). True when that picture still has to be loaded;
    /// when the key changed, whatever was drawn must go (`loaded` is false).
    public mutating func show(_ key: String?) -> Bool {
        if key != self.key {
            self.key = key
            loaded = false
        }
        return key != nil && !loaded
    }

    /// A picture finished loading: true when it's the one shown now (draw it).
    public mutating func didLoad(_ key: String) -> Bool {
        guard key == self.key else { return false }
        loaded = true
        return true
    }

    /// The picture shown now isn't here (asked for offline, say) and a sync has just finished,
    /// so the server can be reached: ask for it again.
    public func asksAgain(after status: SyncCoordinator.Status) -> Bool {
        guard case .idle = status else { return false }
        return key != nil && !loaded
    }
}
