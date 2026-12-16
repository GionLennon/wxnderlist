import Foundation

/// What the app leaves in the app group for its extensions (they can't open the database):
/// whose account it is, the lists the share sheet offers, what the widgets show, and the
/// sign-in their buttons use. All of it belongs to one signed-in account: `begin` when it
/// signs in or opens, `publish` when its data changes, `clear` when it signs out. Both apps
/// go through here, so signing out forgets everything, and a publish that was already on
/// its way can't write it back.
public enum ExtensionFiles {
    private final class State: @unchecked Sendable {
        let lock = NSLock()
        var userID: String?
    }
    private static let state = State()

    public static func begin(userID: String, base: URL? = nil) {
        state.lock.withLock {
            state.userID = userID
            SharedInbox.setOwner(userID, base: base)
        }
    }

    /// Writes what changed. True when the widgets should be drawn again. Safe from any
    /// thread: on a big account, working it out takes too long for the main one.
    @discardableResult
    public static func publish(_ store: Store, userID: String, auth: WidgetActions.Auth, base: URL? = nil) -> Bool {
        guard let choices = try? SharedInbox.choices(store), let snapshot = try? WidgetSnapshot.make(store) else { return false }
        return state.lock.withLock {
            guard state.userID == userID else { return false }
            WidgetActions.saveAuth(auth, base: base)
            SharedInbox.saveLists(choices, base: base)
            return snapshot.save(base: base)
        }
    }

    /// Signed out: the extensions know nothing. What was captured and not added yet stays,
    /// for the account it was captured in (`SharedInbox`).
    public static func clear(base: URL? = nil) {
        state.lock.withLock {
            state.userID = nil
            SharedInbox.setOwner(nil, base: base)
            WidgetActions.saveAuth(nil, base: base)
            WidgetActions.setQueue([], base: base)
            SharedInbox.saveLists([], base: base)
            WidgetSnapshot.empty.save(base: base)
        }
    }
}
