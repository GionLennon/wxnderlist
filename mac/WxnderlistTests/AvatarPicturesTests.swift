import AppKit
import Testing
import WxCore
@testable import Wxnderlist

/// Switching lists makes new rows: a picture already downloaded is there at once (no initials first),
/// and one that isn't downloaded yet is left to the download.
@MainActor @Suite struct AvatarPicturesTests {
    func png() throws -> Data {
        let rep = try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 4, pixelsHigh: 4, bitsPerSample: 8, samplesPerPixel: 4,
                                                hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        return try #require(rep.representation(using: .png, properties: [:]))
    }

    /// Someone with no picture yet (UserRecord's memberwise init isn't public outside WxCore).
    func person() throws -> UserRecord {
        try JSONDecoder().decode(UserRecord.self, from: Data(#"{"id":"u","revision":1,"name":"Noel Hart","email":"n@example.com"}"#.utf8))
    }

    @Test func aDownloadedPictureIsThereWithoutWaiting() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("avatars-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let files = FileCache(directory: folder)
        let key = "avatars/u/\(UUID().uuidString).png"
        var user = try person()
        user.avatarKey = key
        #expect(AvatarPictures.cached(user, files: files) == nil)

        let local = folder.appendingPathComponent(key)
        try FileManager.default.createDirectory(at: local.deletingLastPathComponent(), withIntermediateDirectories: true)
        try png().write(to: local)
        let first = try #require(AvatarPictures.cached(user, files: files))
        // Decoded once: the next row gets the same picture, even with the file gone.
        try FileManager.default.removeItem(at: local)
        #expect(AvatarPictures.cached(user, files: files) === first)
    }

    @Test func noPictureNoLookup() throws {
        let user = try person()
        #expect(AvatarPictures.cached(user) == nil)
    }
}
