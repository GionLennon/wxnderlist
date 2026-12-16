#if canImport(ImageIO)
import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import WxCore

@Suite struct ThumbnailTests {
    @Test func smallFromAFileOnDisk() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("wx-thumb-\(UUIDv7.generate()).png")
        defer { try? FileManager.default.removeItem(at: url) }
        let context = try #require(CGContext(data: nil, width: 400, height: 200, bitsPerComponent: 8, bytesPerRow: 0,
                                             space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(red: 1, green: 0, blue: 0, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 400, height: 200))
        let destination = try #require(CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, try #require(context.makeImage()), nil)
        #expect(CGImageDestinationFinalize(destination))

        let thumb = try #require(Thumbnail.image(at: url, maxPixelSize: 50))
        #expect(thumb.width == 50 && thumb.height == 25)

        let text = url.deletingPathExtension().appendingPathExtension("txt")
        defer { try? FileManager.default.removeItem(at: text) }
        try Data("not a picture".utf8).write(to: text)
        #expect(Thumbnail.image(at: text, maxPixelSize: 50) == nil)
    }
}
#endif
