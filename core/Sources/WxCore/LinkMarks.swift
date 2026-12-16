#if canImport(ImageIO)
import Foundation
import ImageIO

/// What a link item's row draws in its mark slot: the page's image, else the site's
/// icon, else nothing (the row keeps ↗).
///
/// Built so a long list costs only its rows on screen: a row asks `known` while it
/// draws (memory only, never the disk or the network) and starts `load` once; pages
/// are read at most `maxFetches` at a time; pictures are decoded once, small, off
/// the main thread, and kept in a bounded memory cache.
public final class LinkMarks: @unchecked Sendable {
    public static let shared = LinkMarks()

    public enum Kind: Sendable, Equatable { case picture, icon }

    public final class Mark: @unchecked Sendable {
        public let image: CGImage
        public let kind: Kind
        init(image: CGImage, kind: Kind) { self.image = image; self.kind = kind }
    }

    public enum State: Sendable {
        /// Not asked yet (or dropped from memory): draw ↗ and `load`.
        case unknown
        /// Read, and the page has neither image nor icon: ↗ for good.
        case none
        case mark(Mark)
    }

    /// Pages read at once: a fast scroll through a long list doesn't open dozens of connections.
    public static let maxFetches = 4
    /// The square's side decoded: the iPhone's 32-point tile at 3x.
    public static let pixels = 96
    /// Marks kept decoded (96 × 96 × 4 bytes, about 37 KB each).
    public static let keep = 400

    private let previews: LinkPreviews
    private let marks = NSCache<NSString, Mark>()
    private let lock = NSLock()
    private var empty: Set<String> = []
    let gate = Gate(limit: LinkMarks.maxFetches)

    public init(previews: LinkPreviews = .shared) {
        self.previews = previews
        marks.countLimit = LinkMarks.keep
    }

    /// What's in memory for this address, for drawing. Never blocks on the disk or the network.
    public func known(_ address: String) -> State {
        if let mark = marks.object(forKey: address as NSString) { return .mark(mark) }
        return lock.withLock { empty.contains(address) } ? .none : .unknown
    }

    /// Reads (or fetches, the first time) this address's preview and decodes its mark.
    /// A cancelled load that hasn't started its fetch gives `.unknown` and fetches nothing.
    public func load(_ address: String) async -> State {
        if case .unknown = known(address) {} else { return known(address) }
        if await previews.cached(address) == nil {
            await gate.acquire()
            if Task.isCancelled { await gate.release(); return .unknown }
            _ = await previews.preview(address)
            await gate.release()
        }
        let files = previews.files(address)
        let state: State
        if let file = files.image, let image = Self.square(at: file) {
            state = .mark(Mark(image: image, kind: .picture))
        } else if let file = files.icon, let image = Self.square(at: file) {
            state = .mark(Mark(image: image, kind: .icon))
        } else {
            state = .none
        }
        switch state {
        case .mark(let mark): marks.setObject(mark, forKey: address as NSString)
        default: lock.withLock {
            // Bounded like the marks: past `keep * 4` addresses, start over (they're read from disk again).
            if empty.count >= Self.keep * 4 { empty.removeAll() }
            empty.insert(address)
        }
        }
        return state
    }

    /// The picture's middle square, its side at most `pixels` (a wide page image is
    /// decoded so its short side still fills the tile, then cut to the square).
    static func square(at url: URL) -> CGImage? {
        var side = pixels
        if let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
           let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
           let w = properties[kCGImagePropertyPixelWidth] as? Int, let h = properties[kCGImagePropertyPixelHeight] as? Int, w > 0, h > 0 {
            side = min(Int((Double(pixels) * Double(max(w, h)) / Double(min(w, h))).rounded(.up)), pixels * 4)
        }
        guard let image = Thumbnail.image(at: url, maxPixelSize: side) else { return nil }
        let short = min(image.width, image.height)
        return image.cropping(to: CGRect(x: (image.width - short) / 2, y: (image.height - short) / 2, width: short, height: short)) ?? image
    }

    /// Drops this address's mark (Refresh Link Details reads the page again).
    public func forget(_ address: String) {
        marks.removeObject(forKey: address as NSString)
        _ = lock.withLock { empty.remove(address) }
    }

    /// At most `limit` holders at once; the rest wait in order.
    actor Gate {
        let limit: Int
        private(set) var running = 0
        private var waiting: [CheckedContinuation<Void, Never>] = []

        init(limit: Int) { self.limit = limit }

        func acquire() async {
            if running < limit { running += 1; return }
            await withCheckedContinuation { waiting.append($0) }
        }

        func release() {
            if waiting.isEmpty { running -= 1 } else { waiting.removeFirst().resume() }
        }
    }
}
#endif
