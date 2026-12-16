import Foundation

/// How many statements the store ran and how long they took, when WX_PROFILE_SQL is set
/// (performance tests: the iPhone's home screen scrolling). Off, it costs nothing.
public enum QueryProfile {
    public static let enabled = ProcessInfo.processInfo.environment["WX_PROFILE_SQL"] != nil
    private static let lock = NSLock()
    nonisolated(unsafe) private static var count = 0
    nonisolated(unsafe) private static var seconds = 0.0

    static func add(_ duration: TimeInterval) {
        lock.lock(); defer { lock.unlock() }
        count += 1
        seconds += duration
    }

    /// Statements so far and their time in milliseconds.
    public static var totals: (count: Int, milliseconds: Double) {
        lock.lock(); defer { lock.unlock() }
        return (count, seconds * 1000)
    }
}
