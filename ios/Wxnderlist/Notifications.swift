import Foundation
import UIKit
import UserNotifications
import WxCore

/// Reminders as local notifications, reconciled from the synced reminder rows
/// after every change (so a reminder set on the Mac rings on the phone, even
/// offline), plus the app badge. Tapping a notification, or a push about a to-do
/// (docs/push.md), opens the to-do.
@MainActor
final class Notifications: NSObject, @preconcurrency UNUserNotificationCenterDelegate {
    static let shared = Notifications()
    weak var session: Session?

    static func requestPermission(then done: (@Sendable () -> Void)? = nil) {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in done?() }
    }

    // MARK: Settings ▸ Notifications (PushSetting's rules)

    static func permission() async -> PushSetting.Permission {
        switch await UNUserNotificationCenter.current().notificationSettings().authorizationStatus {
        case .notDetermined: .notAsked
        case .denied: .denied
        case .provisional: .quiet
        default: .allowed
        }
    }

    static func words(_ status: PushSetting.Status) -> String {
        switch status {
        case .connecting: String(localized: "Connecting…")
        case .serverOff: String(localized: "This server doesn’t send them")
        case .notAsked: String(localized: "Not allowed yet")
        case .denied: String(localized: "Off")
        case .quiet: String(localized: "Quietly, without banners")
        case .off: String(localized: "Off")
        case .turningOn: String(localized: "Turning on…")
        case .on: String(localized: "On")
        case .unavailable: String(localized: "Not available in this build")
        case .failed: String(localized: "Couldn’t turn on")
        }
    }

    static func title(_ action: PushSetting.Action) -> String {
        switch action {
        case .ask: String(localized: "Allow Notifications")
        case .openSystemSettings: String(localized: "Open Settings")
        case .turnOn: String(localized: "Turn On")
        }
    }

    /// Why there's no device token, once that's known.
    @MainActor static var pushFailure: PushSetting.Failure?

    /// Asks Apple for a device token.
    @MainActor static func registerForPush() {
        pushFailure = nil
        UIApplication.shared.registerForRemoteNotifications()
    }

    /// Does what the Settings button offers, then says it changed (.pushDidChange).
    @MainActor static func perform(_ action: PushSetting.Action, transport: SocketTransport) {
        let changed: @Sendable () -> Void = {
            DispatchQueue.main.async { NotificationCenter.default.post(name: .pushDidChange, object: nil) }
        }
        switch action {
        case .ask:
            requestPermission {
                DispatchQueue.main.async {
                    if PushSetting.wanted { registerForPush() }
                    changed()
                }
            }
        case .openSystemSettings:
            UIApplication.shared.open(URL(string: UIApplication.openNotificationSettingsURLString)!)
        case .turnOn:
            PushSetting.wanted = true
            registerForPush()
            changed()
        }
    }

    /// Set as launching ends (AppDelegate), so a tap that launches the app is delivered.
    func listen() { UNUserNotificationCenter.current().delegate = self }

    func start(_ session: Session) {
        self.session = session
        listen()
        PlaceMover.shared.start()
        openPending()
        // Provisional permission needs no prompt (reminders arrive quietly in
        // Notification Center until you allow them); setting a reminder asks for more.
        Task {
            let settings = await UNUserNotificationCenter.current().notificationSettings()
            if settings.authorizationStatus == .notDetermined {
                _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge, .provisional])
            }
            reconcile()
        }
    }

    func reconcile() {
        guard let session else { return }
        if pending != nil { openPending() }
        var wanted: [String: (title: String, list: String, date: Date, taskID: String)] = [:]
        for r in (try? session.store.fetchAll(ReminderRecord.self)) ?? [] {
            // A relative reminder fires from the to-do's due date as it is here now (the server moves it too).
            guard let task = session.task(r.taskID), !task.completed,
                let date = ReminderRule.effectiveDate(r, due: task.dueDate), date > Date()
            else { continue }
            let at = ReminderRule.iso(date)
            // What it says is part of what's scheduled: a rename or move replaces it.
            let listName = session.list(task.listID).map { $0.displayName } ?? ""
            wanted["\(r.id)@\(at)@\(StableHash.fnv1a(task.title + "\n" + listName))"] = (task.title, listName, date, task.id)
        }
        let center = UNUserNotificationCenter.current()
        let badge = (try? session.store.badgeCount()) ?? 0
        center.setBadgeCount(badge)
        let places = PlaceWatch.on ? ((try? session.store.watchedPlaces()) ?? []) : []
        PlaceMover.shared.refresh(needed: !places.isEmpty)
        center.getPendingNotificationRequests { pending in
            // Places are another kind of request, kept by PlaceWatch.
            PlaceWatch.sync(places, pendingIDs: pending.map(\.identifier))
            let have = Set(pending.map(\.identifier).filter { !$0.hasPrefix(PlaceWatch.prefix) })
            center.removePendingNotificationRequests(withIdentifiers: Array(have.subtracting(wanted.keys)))
            for (id, r) in wanted where !have.contains(id) {
                let content = UNMutableNotificationContent()
                content.title = r.title
                content.subtitle = r.list
                content.sound = .default
                content.userInfo = ["task_id": r.taskID]
                let parts = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .second], from: r.date)
                center.add(UNNotificationRequest(identifier: id, content: content, trigger: UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)))
            }
        }
    }

    /// What's scheduled (for automated checks).
    func pendingCount() async -> Int { await UNUserNotificationCenter.current().pendingNotificationRequests().count }

    #if DEBUG
    /// iOS's notification service takes a notification from this app (bin/ios-check asks
    /// before its reminder check). Asks for the quiet permission first, as `start` does. Waits for as long
    /// as the service does: after a boot it can be minutes before it answers anything.
    func takesOne() async -> Bool {
        let center = UNUserNotificationCenter.current()
        if await Self.permission() == .notAsked {
            _ = try? await center.requestAuthorization(options: [.alert, .sound, .badge, .provisional])
        }
        let request = UNNotificationRequest(identifier: "automation-probe", content: UNMutableNotificationContent(),
                                            trigger: UNTimeIntervalNotificationTrigger(timeInterval: 86400, repeats: false))
        do { try await center.add(request) } catch { return false }
        center.removePendingNotificationRequests(withIdentifiers: [request.identifier])
        return true
    }
    #endif

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound, .list]
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let info = response.notification.request.content.userInfo
        guard let id = info["task_id"] as? String else { return }
        pending = (id, info["list_id"] as? String, Date())
        openPending()
    }

    /// A tapped notification not opened yet: it launched the app before the
    /// session started, or it's a push (docs/push.md) about a to-do that
    /// hasn't synced (its list opens meanwhile). Tried again after each
    /// change, for a minute.
    private var pending: (taskID: String, listID: String?, at: Date)?

    func openPending() {
        guard let p = pending, let session else { return }
        if let task = session.task(p.taskID) {
            session.path = [.list(task.listID), .task(p.taskID)]
            pending = nil
        } else {
            if let listID = p.listID, session.list(listID) != nil, session.path != [.list(listID)] { session.path = [.list(listID)] }
            if Date().timeIntervalSince(p.at) > 60 { pending = nil }
        }
    }
}

extension Notification.Name {
    /// Push for this iPhone changed (permission asked, registered, turned on or off): Settings redraws.
    static let pushDidChange = Notification.Name("WxPushDidChange")
}
