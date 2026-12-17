import CoreLocation
import UserNotifications
import WxCore

/// Reminders at a place, on this phone: each one the server has for me becomes a local notification that iOS
/// fires itself when I arrive at or leave the circle, with the app closed (no server, no push). Each phone
/// does it on its own, and a switch here turns it off for this phone only (the places stay).
/// iOS watches at most 20 places per app, so it watches the 20 nearest to where this phone last was.
nonisolated enum PlaceWatch {
    static let prefix = "place@"
    static let limit = 20
    private static let key = "wx.placeRemindersOn"

    /// This phone tells me about places (the default).
    static var on: Bool {
        get { UserDefaults.standard.object(forKey: key) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: key) }
    }

    /// What's scheduled is part of the id, so moving the place, renaming the to-do or moving it replaces it.
    static func id(_ p: WatchedPlace) -> String {
        let facts = "\(p.latitude),\(p.longitude),\(p.radius),\(p.trigger.rawValue)\n\(p.title)\n\(p.list)\n\(p.name ?? "")"
        return "\(prefix)\(p.reminderID)@\(StableHash.fnv1a(facts))"
    }

    static func request(_ p: WatchedPlace) -> UNNotificationRequest {
        let id = id(p)
        let content = UNMutableNotificationContent()
        content.title = p.title
        content.subtitle = p.list
        switch (p.trigger, p.name) {
        case (.arrive, let name?): content.body = String(localized: "You're at \(name)")
        case (.arrive, nil): content.body = String(localized: "You've arrived")
        case (.leave, let name?): content.body = String(localized: "You've left \(name)")
        case (.leave, nil): content.body = String(localized: "You've left")
        }
        content.sound = .default
        content.userInfo = ["task_id": p.taskID]
        let region = CLCircularRegion(center: CLLocationCoordinate2D(latitude: p.latitude, longitude: p.longitude),
                                      radius: CLLocationDistance(p.radius), identifier: id)
        region.notifyOnEntry = p.trigger == .arrive
        region.notifyOnExit = p.trigger == .leave
        // Every time I arrive (or leave) until the to-do is done: a one-shot would be scheduled again
        // each time the app opens.
        return UNNotificationRequest(identifier: id, content: content, trigger: UNLocationNotificationTrigger(region: region, repeats: true))
    }

    /// Makes what's scheduled match `places` (none when this phone has them off): adds the new, removes the rest.
    static func sync(_ places: [WatchedPlace], pendingIDs: [String]) {
        let center = UNUserNotificationCenter.current()
        // Too many for iOS: the nearest to where this phone last was (its last known position; none
        // yet, a steady pick). This runs when the app opens and after each background refresh.
        let here = CLLocationManager().location?.coordinate
        let watch = WatchedPlace.nearest(places, latitude: here?.latitude, longitude: here?.longitude, limit: limit)
        let wanted = Dictionary(watch.map { (id($0), $0) }, uniquingKeysWith: { a, _ in a })
        let have = Set(pendingIDs.filter { $0.hasPrefix(prefix) })
        center.removePendingNotificationRequests(withIdentifiers: Array(have.subtracting(wanted.keys)))
        for (id, place) in wanted where !have.contains(id) { center.add(request(place)) }
    }
}

/// With "Always" allowed, iOS wakes the app when the phone has moved a good way (about half a kilometre, cheap
/// on the battery), and the nearest 20 places are picked again. Without it, they're picked when the app opens.
@MainActor
final class PlaceMover: NSObject, CLLocationManagerDelegate {
    static let shared = PlaceMover()
    private let manager = CLLocationManager()

    /// Set as the app starts, so a wake-up for a move is delivered.
    func start() { manager.delegate = self }

    /// Watching moves is worth it with places to watch, this phone on, and "Always" allowed.
    func refresh(needed: Bool) {
        if needed, PlaceWatch.on, manager.authorizationStatus == .authorizedAlways {
            manager.startMonitoringSignificantLocationChanges()
        } else {
            manager.stopMonitoringSignificantLocationChanges()
        }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor in Notifications.shared.reconcile() }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        Task { @MainActor in Notifications.shared.reconcile() }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {}
}

/// Where I am now, once, for "Use my location"; and what the Location permission is.
@MainActor
final class WhereAmI: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published var status: CLAuthorizationStatus
    @Published var found: CLLocationCoordinate2D?
    @Published var failed = false
    private let manager = CLLocationManager()
    /// "Use my location" was tapped: look once permission is there (the first callback comes with no tap).
    private var wantsLocation = false
    /// A place is being picked and "While using" isn't asked yet: "Always" follows it.
    private var wantsAlways = false

    override init() {
        status = manager.authorizationStatus
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
    }

    var denied: Bool { status == .denied || status == .restricted }

    /// Asks for permission the first time, then looks once.
    func look() {
        failed = false
        wantsLocation = true
        if status == .notDetermined { manager.requestWhenInUseAuthorization() } else if !denied { manager.requestLocation() }
    }

    /// Asked when a place is picked, so a reminder at one can fire: "While using", then "Always" (once).
    func ask() {
        if status == .notDetermined { wantsAlways = true; manager.requestWhenInUseAuthorization() } else { askAlways() }
    }

    private func askAlways() {
        guard status == .authorizedWhenInUse, !UserDefaults.standard.bool(forKey: "wx.askedAlwaysForPlaces") else { return }
        UserDefaults.standard.set(true, forKey: "wx.askedAlwaysForPlaces")
        manager.requestAlwaysAuthorization()
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let s = manager.authorizationStatus
        Task { @MainActor in
            self.status = s
            if self.wantsLocation, self.found == nil, s == .authorizedWhenInUse || s == .authorizedAlways { self.manager.requestLocation() }
            if self.wantsAlways, s == .authorizedWhenInUse { self.wantsAlways = false; self.askAlways() }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let c = locations.last?.coordinate else { return }
        Task { @MainActor in self.found = c }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in self.failed = true }
    }
}
