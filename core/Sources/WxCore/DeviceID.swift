import Foundation

/// The random id an app keeps for the device it's on. It goes with every sign-in, so signing in
/// again here replaces this device's last sign-in instead of adding another to Settings ▸
/// Account ▸ Signed in on. It says nothing about the hardware, and it signs nobody in.
public enum DeviceID {
    /// The one kept, or a new one once it's written. Nil when it can't be kept: an id that's
    /// new each time would be no use.
    public static func kept(read: () -> String?, write: (String) throws -> Void) -> String? {
        if let kept = read(), UUID(uuidString: kept) != nil { return kept }
        let new = UUIDv7.generate()
        return (try? write(new)) == nil ? nil : new
    }

    /// Kept in a file.
    public static func kept(in file: URL) -> String? {
        kept(read: { try? String(contentsOf: file, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines) }, write: {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data($0.utf8).write(to: file, options: .atomic)
        })
    }

    /// Deletes what's in an app's folder except its id's file: signing out forgets the account,
    /// and the device stays the same one.
    public static func emptyFolder(keeping file: URL) {
        let folder = file.deletingLastPathComponent()
        for name in (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [] where name != file.lastPathComponent {
            try? FileManager.default.removeItem(at: folder.appendingPathComponent(name))
        }
    }
}
