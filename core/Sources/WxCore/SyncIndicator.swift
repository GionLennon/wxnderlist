import Foundation

/// What a client shows of syncing: the arrows while a sync runs (and for at least
/// `minimumShown` after the latest one started, so a quick sync doesn't flicker),
/// Offline only when the server can't be reached, "Couldn't sync" for other failures,
/// the server's words when it's limiting.
/// Nothing once it's idle. The first sync after signing in shows like any other.
public enum SyncIndicator: Equatable, Sendable {
    case syncing
    case offline(String)
    /// A sync failed though the server could be reached (it's tried again by itself).
    case couldntSync(String)
    case limited(String)

    public static let minimumShown: TimeInterval = 2

    /// `lastStarted`: when the latest sync began (nil: none yet on this device).
    public static func look(_ status: SyncCoordinator.Status, lastStarted: Date?, now: Date = Date(),
                            minimumShown: TimeInterval = minimumShown) -> SyncIndicator? {
        switch status {
        case .syncing: return .syncing
        case .offline(let why): return .offline(why)
        case .failed(let why): return .couldntSync(why)
        case .limited(let why): return .limited(why)
        case .idle:
            guard let lastStarted, now < lastStarted.addingTimeInterval(minimumShown) else { return nil }
            return .syncing
        }
    }

    /// The SF Symbol each one draws.
    public var symbol: String {
        switch self {
        case .syncing: "arrow.triangle.2.circlepath"
        case .offline: "icloud.slash"
        case .couldntSync: "exclamationmark.arrow.triangle.2.circlepath"
        case .limited: "exclamationmark.icloud"
        }
    }
}
