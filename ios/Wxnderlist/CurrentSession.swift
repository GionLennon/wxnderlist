import SwiftUI

/// The signed-in account's session, for views: `@CurrentSession var session`.
///
/// It's the one the root view put in the environment. SwiftUI sometimes updates a view before passing
/// the environment on (a sheet opening in the iPhone app on a Mac, an iPhone Duo folding), and a plain
/// `@Environment(Session.self)` stops the app then. This takes the app's session instead.
/// bin/ios_environment_test.py keeps the plain ones out.
@propertyWrapper
struct CurrentSession: DynamicProperty {
    @Environment(Session.self) private var given: Session?

    var wrappedValue: Session {
        guard let session = given ?? AppState.latestSession else { preconditionFailure("a signed-in screen with nobody signed in") }
        return session
    }
}
