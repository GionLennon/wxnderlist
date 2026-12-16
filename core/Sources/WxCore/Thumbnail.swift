#if canImport(ImageIO)
import Foundation
import ImageIO

/// A small picture of an image file, read from disk by ImageIO without
/// decoding the whole image (a photo can be up to the file limit, 1 GB).
public enum Thumbnail {
    /// The image at `url`, scaled so its longer side is at most `maxPixelSize`
    /// (turned upright, as its EXIF says). Nil if it isn't an image.
    public static func image(at url: URL, maxPixelSize: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }
}
#endif
