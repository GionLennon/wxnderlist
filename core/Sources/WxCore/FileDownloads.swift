import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

extension FileRecord {
    /// Its name for a file on this device. Whoever attached it chose the name, so it can't point
    /// to another folder.
    public var safeName: String {
        let plain = name.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: "\0", with: "")
        return ["", ".", ".."].contains(plain) ? "file" : plain
    }
}

/// Download in a to-do's ⋯ menu: every file attached to it that has finished uploading.
public enum FileDownloads {
    public static func ready(_ files: [FileRecord]) -> [FileRecord] { files.filter { $0.state == "ready" } }

    /// The menu item's words for these files (nil: nothing to download, so no item).
    public static func menuTitle(_ files: [FileRecord]) -> String? {
        switch ready(files).count {
        case 0: nil
        case 1: "Download"
        default: "Download All"
        }
    }
}

extension SyncEngine {
    /// Downloads a URL straight to disk (never into memory), replacing whatever
    /// is at `destination`.
    static func download(_ url: URL, to destination: URL) async throws {
        let (temp, response) = try await URLSession.shared.download(from: url)
        defer { try? FileManager.default.removeItem(at: temp) }
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw EngineError.notFound(url.lastPathComponent) }
        try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? FileManager.default.removeItem(at: destination)
        try FileManager.default.moveItem(at: temp, to: destination)
    }

    /// Downloads a file's bytes to `destination`. Streams through disk, so a
    /// large file never sits in memory.
    public func downloadFile(_ file: FileRecord, to destination: URL) async throws {
        try await Self.download(try await downloadURL(file: file.id), to: destination)
    }

    /// A file's bytes in memory. For small files and tests; anything else
    /// should use `downloadFile(_:to:)`.
    public func fileData(_ file: FileRecord) async throws -> Data {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("wx-file-\(UUIDv7.generate())")
        defer { try? FileManager.default.removeItem(at: folder) }
        let local = folder.appendingPathComponent("file")
        try await downloadFile(file, to: local)
        return try Data(contentsOf: local)
    }
}
