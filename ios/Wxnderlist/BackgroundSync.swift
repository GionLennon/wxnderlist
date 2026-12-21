import BackgroundTasks
import OSLog
import UIKit
import WxCore

/// Background refresh: iOS wakes the app now and then (a BGAppRefreshTask),
/// and it runs its usual sync over its socket (`SyncCoordinator`), so the
/// lists are current when it's opened. Registered at launch (AppDelegate),
/// asked for again each time one runs and each time the app goes to the
/// background. iOS decides when, if at all: Low Power Mode and Settings ▸
/// General ▸ Background App Refresh turn it off, and it learns how often
/// the app is used. The timing, the deadline and the outcome are WxCore's
/// (`BackgroundRefresh`, `BackgroundSyncRun`), unit-tested there.
enum BackgroundSync {
    /// "<bundle ID>.refresh", as Info.plist's BGTaskSchedulerPermittedIdentifiers lists it.
    static var identifier: String { BackgroundRefresh.identifier(bundleID: Bundle.main.bundleIdentifier ?? "") }

    /// Markers for each step of a background sync (Console, `log stream --predicate 'category == "background"'`).
    static let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "Wxnderlist", category: "background")

    /// At launch, before it finishes (BGTaskScheduler's rule).
    static func register() {
        let registered = BGTaskScheduler.shared.register(forTaskWithIdentifier: identifier, using: .main) { task in
            MainActor.assumeIsolated { handle(task) }
        }
        if !registered { print("WX background refresh: \(identifier) isn't in BGTaskSchedulerPermittedIdentifiers") }
        if Account.load() != nil { schedule() }
    }

    /// Asks for the next refresh (it replaces one already asked for).
    static func schedule(now: Date = Date()) {
        let request = BGAppRefreshTaskRequest(identifier: identifier)
        request.earliestBeginDate = BackgroundRefresh.earliestBegin(after: now)
        do {
            try BGTaskScheduler.shared.submit(request)
        } catch {
            // The simulator has no background refresh (BGTaskScheduler says "unavailable").
            print("WX background refresh not scheduled: \(error)")
        }
    }

    /// Signed out: nothing to refresh.
    static func cancel() {
        BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: identifier)
    }

    /// iOS woke the app: sync, then say how it went. The next one is asked for
    /// first, so a run that's cut short still has a next time.
    static func handle(_ task: some RefreshTask) {
        guard let session = AppState.instance.session else {
            task.setTaskCompleted(success: true)
            return
        }
        log.notice("refresh: began")
        schedule()
        log.notice("refresh: next one asked for")
        let run = session.backgroundRun()
        // Time's up: close the socket and stop; the run reports `.expired` and the task completes below.
        task.expirationHandler = {
            log.notice("refresh: iOS says time's up")
            Task { await run.expire() }
        }
        Task {
            let outcome = await run.run()
            log.notice("refresh: sync \(String(describing: outcome), privacy: .public)")
            // The widget and Spotlight show what came in (the app may be suspended before the usual second's wait).
            session.publishNow()
            log.notice("refresh: widget and Spotlight updated")
            task.expirationHandler = nil
            task.setTaskCompleted(success: BackgroundRefresh.succeeded(outcome))
            log.notice("refresh: completed")
        }
    }
}

/// What `handle` needs of a BGTask (automation passes its own, Automation.swift).
protocol RefreshTask: AnyObject {
    var expirationHandler: (() -> Void)? { get set }
    func setTaskCompleted(success: Bool)
}

extension BGTask: RefreshTask {}

final class AppDelegate: NSObject, UIApplicationDelegate {
    private var lateTips: Task<Void, Never>?

    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        BackgroundSync.register()
        Notifications.shared.listen()
        lateTips = TipJarStore.finishLateTips()
        return true
    }

    /// Push (docs/push.md): the device token, for the signed-in account's server.
    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        guard let transport = AppState.shared?.session?.transport, PushSetting.wanted else { return }
        let device = PushDevice(
            token: deviceToken, platform: "ios", environment: PushDevice.environment(profile: PushDevice.embeddedProfile()),
            bundleID: Bundle.main.bundleIdentifier ?? "")
        Task {
            await transport.registerPush(device)
            await MainActor.run { NotificationCenter.default.post(name: .pushDidChange, object: nil) }
        }
    }

    func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {
        NSLog("push: no device token: \(error)")
        Notifications.pushFailure = PushSetting.Failure(error)
        NotificationCenter.default.post(name: .pushDidChange, object: nil)
    }
}
