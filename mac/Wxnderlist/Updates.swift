import AppKit
import Sparkle
import WxCore

/// Updates for the website download (Sparkle; docs/mac-updates.md). Checks once
/// a day, downloads quietly and installs when you quit. Off in development builds
/// (no feed), and in snapshot runs.
@MainActor
enum Updates {
    static let settings = UpdateSettings(info: Bundle.main.infoDictionary ?? [:])
    private static var controller: SPUStandardUpdaterController?

    static var isOn: Bool { controller != nil }

    static func start() {
        guard settings != nil, !Checks.running else { return }
        let controller = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil)
        self.controller = controller
        // bin/update-check doesn't wait a day (it runs a release build, so this is in releases).
        if ProcessInfo.processInfo.environment["WX_UPDATE_NOW"] != nil { controller.updater.checkForUpdatesInBackground() }
    }

    static func check() { controller?.checkForUpdates(nil) }
}

extension AppDelegate {
    @objc func checkForUpdates(_ sender: Any?) { Updates.check() }
}
