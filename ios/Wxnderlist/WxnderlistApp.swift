import SwiftUI

@main
struct WxnderlistApp: App {
    /// Registers background refresh at launch (BackgroundSync).
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var app = AppState.instance

    var body: some Scene {
        WindowGroup {
            RootView().environment(app)
        }
    }
}
