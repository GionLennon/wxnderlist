import SwiftUI

@main
struct WxnderlistApp: App {
    /// Registers background refresh at launch (BackgroundSync).
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        WindowGroup {
            RootView()
        }
    }
}
