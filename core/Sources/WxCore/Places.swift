import Foundation
import GRDB

/// Reminders at a place: arriving at or leaving a circle. The server keeps them (mode "place"),
/// each phone watches the ones it's set to (`PlaceWatch`), and nothing is scheduled by time.
public enum PlaceTrigger: String, Sendable, CaseIterable {
    case arrive, leave

    public var label: String { self == .arrive ? "When I arrive" : "When I leave" }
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
        guard (-90...90).contains(latitude), (-180...180).contains(longitude) else { throw EngineError.invalid("that place isn't on the map") }
        guard PlaceLimits.radius.contains(radius) else { throw EngineError.invalid("the circle goes from 50 m to 5 km") }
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
