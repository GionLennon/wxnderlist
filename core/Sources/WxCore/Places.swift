import Foundation
import GRDB

/// Reminders at a place: arriving at or leaving a circle. The server keeps them (mode "place"),
/// each phone watches the ones it's set to (`PlaceWatch`), and nothing is scheduled by time.
public enum PlaceTrigger: String, Sendable, CaseIterable {
    case arrive, leave

    public var label: String { self == .arrive ? String(localized: "When I arrive") : String(localized: "When I leave") }
}

/// A place picked for a to-do that isn't added yet (the add field's Place chip).
public struct PlaceChoice: Equatable, Sendable {
    public var latitude: Double
    public var longitude: Double
    public var name: String?
    public var radius = PlaceLimits.defaultRadius
    public var trigger = PlaceTrigger.arrive

    public init(latitude: Double, longitude: Double, name: String?, radius: Int = PlaceLimits.defaultRadius, trigger: PlaceTrigger = .arrive) {
        self.latitude = latitude
        self.longitude = longitude
        self.name = name
        self.radius = radius
        self.trigger = trigger
    }
}

public enum PlaceLimits {
    /// The server's range for the circle, in metres.
    public static let radius = 50...5000
    public static let defaultRadius = 150
}

/// What a phone needs to watch one place and say what it's for.
public struct WatchedPlace: Equatable, Sendable {
    public var reminderID: String
    public var taskID: String
    public var title: String
    public var list: String
    public var latitude: Double
    public var longitude: Double
    public var radius: Int
    public var name: String?
    public var trigger: PlaceTrigger
}

extension WatchedPlace {
    /// Metres from a point to the edge of this place's circle (0 inside it).
    public func distance(fromLatitude lat: Double, longitude lon: Double) -> Double {
        let r = 6_371_000.0, rad = Double.pi / 180
        let dLat = (latitude - lat) * rad, dLon = (longitude - lon) * rad
        let a = sin(dLat / 2) * sin(dLat / 2) + cos(lat * rad) * cos(latitude * rad) * sin(dLon / 2) * sin(dLon / 2)
        return max(0, 2 * r * asin(min(1, sqrt(a))) - Double(radius))
    }

    /// The `limit` places to watch: the nearest to where I am (by the circle's edge), ties and an unknown
    /// position in a steady order. iOS watches only so many; the rest are taken up when I've moved.
    public static func nearest(_ places: [WatchedPlace], latitude: Double?, longitude: Double?, limit: Int) -> [WatchedPlace] {
        let steady = places.sorted { $0.reminderID < $1.reminderID }
        guard let latitude, let longitude else { return Array(steady.prefix(limit)) }
        let by = steady.map { ($0, $0.distance(fromLatitude: latitude, longitude: longitude)) }
        return Array(by.sorted { $0.1 != $1.1 ? $0.1 < $1.1 : $0.0.reminderID < $1.0.reminderID }.prefix(limit).map(\.0))
    }
}

extension Store {
    /// My places for to-dos that are still open and not deleted, the nearest-first order being the phone's to make.
    public func watchedPlaces() throws -> [WatchedPlace] {
        guard let me = try currentUserID() else { return [] }
        let rows = try read { db in
            try ReminderRecord.filter(Column("user_id") == me && Column("mode") == "place").fetchAll(db)
        }
        var out: [WatchedPlace] = []
        for r in rows {
            guard let lat = r.latitude, let lon = r.longitude, let radius = r.radius,
                  let trigger = r.placeTrigger.flatMap(PlaceTrigger.init(rawValue:)),
                  let task = try fetch(TaskRecord.self, id: r.taskID), !task.completed
            else { continue }
            let listName = try fetch(ListRecord.self, id: task.listID)?.displayName ?? ""
            out.append(WatchedPlace(reminderID: r.id, taskID: task.id, title: task.title, list: listName, latitude: lat,
                                    longitude: lon, radius: radius, name: r.placeName, trigger: trigger))
        }
        return out
    }
}

extension SyncEngine {
    /// Sets (or moves) my reminder at a place for a to-do. A to-do keeps its reminder by time next to it.
    public func setPlaceReminder(task taskID: String, latitude: Double, longitude: Double, radius: Int,
                                 name: String?, trigger: PlaceTrigger) throws {
        _ = try task(taskID)
        guard (-90...90).contains(latitude), (-180...180).contains(longitude) else { throw EngineError.invalid(String(localized: "that place isn't on the map")) }
        guard PlaceLimits.radius.contains(radius) else { throw EngineError.invalid(String(localized: "the circle goes from 50 m to 5 km")) }
        let name = name?.trimmingCharacters(in: .whitespacesAndNewlines)
        let shown = (name?.isEmpty ?? true) ? nil : String(name!.prefix(120))
        if let existing = try store.placeReminder(forTask: taskID) {
            try edit(ReminderRecord.self, existing.id) {
                $0.latitude = latitude
                $0.longitude = longitude
                $0.radius = radius
                $0.placeName = shown
                $0.placeTrigger = trigger.rawValue
            }
        } else {
            try insertNew(ReminderRecord(id: UUIDv7.generate(), revision: 0, userID: userID, taskID: taskID, remindAt: "",
                                         mode: "place", latitude: latitude, longitude: longitude, radius: radius,
                                         placeName: shown, placeTrigger: trigger.rawValue))
        }
    }

    public func clearPlaceReminder(task taskID: String) throws {
        guard let existing = try store.placeReminder(forTask: taskID) else { return }
        try deleteEntity(ReminderRecord.self, existing.id)
    }
}
