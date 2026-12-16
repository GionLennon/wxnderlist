import Foundation

/// What `wx --version` says, and the MCP servers' serverInfo.
public enum WxVersion {
    public static let number = "0.1.0"

    /// "0.1.0 (built 2026-12-07 14:03 UTC)": the build's time is the executable's,
    /// so an agent can tell an old install from a fresh one.
    public static func described(executable: URL? = Bundle.main.executableURL) -> String {
        guard let executable, let built = (try? FileManager.default.attributesOfItem(atPath: executable.path))?[.modificationDate] as? Date else { return number }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "yyyy-MM-dd HH:mm"
        return "\(number) (built \(f.string(from: built)) UTC)"
    }
}
