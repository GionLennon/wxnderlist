import Foundation

/// Which files are videos (they show a frame and play in place on the Mac), and how a
/// video's length reads on its tile.
public enum Videos {
    /// The endings of videos AVFoundation plays, for files sent without a video content type.
    static let endings: Set<String> = ["mov", "mp4", "m4v", "3gp", "3g2"]

    /// A video: its content type says so, or (sent as bytes, "application/octet-stream") its name's ending.
    public static func isVideo(contentType: String, name: String) -> Bool {
        let type = contentType.lowercased()
        if type.hasPrefix("video/") { return true }
        guard type.isEmpty || type == "application/octet-stream" else { return false }
        let ending = (name as NSString).pathExtension.lowercased()
        return endings.contains(ending)
    }

    public static func isVideo(_ file: FileRecord) -> Bool { isVideo(contentType: file.contentType, name: file.name) }

    /// A length as a player shows it: "0:07", "4:32", "1:02:03". Nil when there is none to show
    /// (unknown, not a number, or under half a second).
    public static func lengthLabel(seconds: Double) -> String? {
        guard seconds.isFinite, seconds >= 0.5 else { return nil }
        let total = Int(seconds.rounded())
        let h = total / 3600, m = (total % 3600) / 60, s = total % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    }
}
