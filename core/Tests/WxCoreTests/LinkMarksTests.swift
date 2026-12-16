#if canImport(ImageIO)
import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import WxCore

/// A link row's mark: the page's image, else the site's icon,
/// else ↗; decoded small; never more than `maxFetches` pages read at once.
@Suite struct LinkMarksTests {
    static func png(width: Int, height: Int) throws -> Data {
        let context = try #require(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                             space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(red: 0.5, green: 0.55, blue: 0.3, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let data = NSMutableData()
        let destination = try #require(CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, try #require(context.makeImage()), nil)
        #expect(CGImageDestinationFinalize(destination))
        return data as Data
    }

    /// Pages and pictures served from memory: what each address's page says, and which pictures exist.
    static func marks(pages: [String: String], pictures: [String: Data]) -> (LinkMarks, LinkPreviews) {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("wx-marks-\(UUIDv7.generate())")
        let previews = LinkPreviews(directory: dir, loader: { url in pages[url.absoluteString].map { ($0, url) } },
                                    fetcher: { url in pictures[url.absoluteString] })
        return (LinkMarks(previews: previews), previews)
    }

    @Test func thePageImageThenTheIconThenNothing() async throws {
        let big = try Self.png(width: 1200, height: 630)
        let icon = try Self.png(width: 32, height: 32)
        let (marks, _) = Self.marks(pages: [
            "https://shop.example/coat": #"<meta property="og:image" content="/coat.png"><link rel="icon" href="/i.png">"#,
            "https://shop.example/bare": #"<link rel="icon" href="/i.png">"#,
            "https://plain.example/": "<title>Nothing here</title>",
            "https://old.example/": "<title>Only a favicon.ico</title>",
        ], pictures: [
            "https://shop.example/coat.png": big,
            "https://shop.example/i.png": icon,
            "https://old.example/favicon.ico": icon,
        ])

        guard case .unknown = marks.known("https://shop.example/coat") else { Issue.record("drew before loading"); return }

        guard case .mark(let picture) = await marks.load("https://shop.example/coat") else { Issue.record("no picture"); return }
        #expect(picture.kind == .picture)
        // Decoded small (not at the page image's 1200 pixels) and cut to its middle square.
        #expect(picture.image.width == LinkMarks.pixels && picture.image.height == LinkMarks.pixels)
        // Known from memory from then on (what a row draws with).
        guard case .mark = marks.known("https://shop.example/coat") else { Issue.record("not kept"); return }

        guard case .mark(let named) = await marks.load("https://shop.example/bare") else { Issue.record("no icon"); return }
        #expect(named.kind == .icon)
        // An icon isn't blown up: it stays its own 32 pixels.
        #expect(named.image.width == 32)
        guard case .mark(let guessed) = await marks.load("https://old.example/") else { Issue.record("no favicon.ico"); return }
        #expect(guessed.kind == .icon)

        guard case .none = await marks.load("https://plain.example/") else { Issue.record("expected ↗"); return }
        guard case .none = marks.known("https://plain.example/") else { Issue.record("↗ not remembered"); return }
    }

    @Test func forgetReadsAgain() async throws {
        let (marks, _) = Self.marks(pages: ["https://a.example/": #"<link rel="icon" href="/i.png">"#],
                                    pictures: ["https://a.example/i.png": try Self.png(width: 16, height: 16)])
        _ = await marks.load("https://a.example/")
        marks.forget("https://a.example/")
        guard case .unknown = marks.known("https://a.example/") else { Issue.record("still known"); return }
    }

    @Test func theGateLetsFourThroughAtOnce() async {
        let gate = LinkMarks.Gate(limit: LinkMarks.maxFetches)
        let peak = Peak()
        await withTaskGroup(of: Void.self) { group in
            for _ in 0..<20 {
                group.addTask {
                    await gate.acquire()
                    await peak.enter()
                    try? await Task.sleep(for: .milliseconds(5))
                    await peak.leave()
                    await gate.release()
                }
            }
        }
        #expect(await peak.most == LinkMarks.maxFetches)
        #expect(await gate.running == 0)
    }

    actor Peak {
        var now = 0, most = 0
        func enter() { now += 1; most = max(most, now) }
        func leave() { now -= 1 }
    }
}
#endif
