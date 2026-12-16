import AppKit
import Testing
@testable import Wxnderlist

/// Drops on the page, read from pasteboards made the way each app makes them.
@MainActor @Suite struct PageDropTests {
    /// A pasteboard of its own (not the general one, nor a real drag's).
    func pasteboard(_ write: (NSPasteboard) -> Void) -> NSPasteboard {
        let pasteboard = NSPasteboard(name: NSPasteboard.Name("wx-test-\(UUID().uuidString)"))
        pasteboard.clearContents()
        write(pasteboard)
        return pasteboard
    }

    func file(_ name: String, _ text: String = "tiles") throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("wx-drop-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent(name)
        try Data(text.utf8).write(to: url)
        return url
    }

    @Test func finderFilesAreFiles() throws {
        let a = try file("Tile sample.png"), b = try file("Grout.pdf")
        let contents = PageDrop.read(pasteboard { $0.writeObjects([a as NSURL, b as NSURL]) })
        #expect(contents.files.map(\.lastPathComponent) == ["Tile sample.png", "Grout.pdf"])
        #expect(contents.promises.isEmpty && contents.links.isEmpty)
    }

    @Test func listRowsAreItemsToLink() {
        // A row dragged from the list carries its id and its title as text: it links, nothing is typed.
        let contents = PageDrop.read(pasteboard { board in
            board.writeObjects(["0193-a", "0193-b"].map { id in
                let item = NSPasteboardItem()
                item.setString(id, forType: .wxTasks)
                item.setString("Bread", forType: .string)
                return item
            })
        })
        #expect(contents.items == ["0193-a", "0193-b"])
        #expect(contents.files.isEmpty && contents.promises.isEmpty && contents.links.isEmpty)
        #expect(PageDrop.operation(pasteboard { board in
            let item = NSPasteboardItem()
            item.setString("0193-a", forType: .wxTasks)
            board.writeObjects([item])
        }) == .link)
        #expect(PageDrop.operation(pasteboard { $0.writeObjects([URL(string: "https://example.com")! as NSURL]) }) == .copy)
        #expect(PageDrop.operation(pasteboard { $0.setString("just words", forType: .string) }) == [])
    }

    @Test func safariAddressIsALink() {
        // Safari puts the address as a URL and as text.
        let contents = PageDrop.read(pasteboard {
            $0.writeObjects([URL(string: "https://example.com/grout")! as NSURL])
            $0.setString("https://example.com/grout", forType: .string)
        })
        #expect(contents.links == [URL(string: "https://example.com/grout")!])
        #expect(contents.files.isEmpty && contents.promises.isEmpty)
    }

    @Test func mailMessageIsALink() {
        let contents = PageDrop.read(pasteboard { $0.writeObjects([URL(string: "message:%3Cabc@example.com%3E")! as NSURL]) })
        #expect(contents.links.map(\.scheme) == ["message"])
    }

    @Test func plainTextIsNotADrop() {
        // Typed in by the text view where it's dropped, not a block.
        #expect(PageDrop.read(pasteboard { $0.setString("Socks and a hat", forType: .string) }).isEmpty)
        // Text that only looks like an address is text too (no URL on the pasteboard).
        #expect(PageDrop.read(pasteboard { $0.setString("example.com", forType: .string) }).isEmpty)
    }

    @Test func aFileWinsOverItsAddress() throws {
        // Some apps give a file and where it came from: the file is what was dragged.
        let a = try file("Tile sample.png")
        let contents = PageDrop.read(pasteboard { $0.writeObjects([a as NSURL, URL(string: "https://example.com/tile.png")! as NSURL]) })
        #expect(contents.files.map(\.lastPathComponent) == ["Tile sample.png"])
        #expect(contents.links.isEmpty)
    }

    /// Writes a promised file when asked, as Photos or Mail does.
    final class Promiser: NSObject, NSFilePromiseProviderDelegate {
        let name: String, text: String
        init(name: String, text: String) { self.name = name; self.text = text }
        func filePromiseProvider(_ provider: NSFilePromiseProvider, fileNameForType fileType: String) -> String { name }
        func filePromiseProvider(_ provider: NSFilePromiseProvider, writePromiseTo url: URL, completionHandler: @escaping ((any Error)?) -> Void) {
            do { try Data(text.utf8).write(to: url); completionHandler(nil) } catch { completionHandler(error) }
        }
    }

    @Test func photosPromisesArePromises() {
        // Photos (and Mail's attachments) promise files: read as promises, not as text or links.
        // (Receiving them needs a real drag: promises only deliver within a dragging session.)
        let first = Promiser(name: "IMG_0001.jpeg", text: "one"), second = Promiser(name: "IMG_0002.jpeg", text: "two")
        let providers = [NSFilePromiseProvider(fileType: "public.jpeg", delegate: first), NSFilePromiseProvider(fileType: "public.jpeg", delegate: second)]
        let contents = PageDrop.read(pasteboard { $0.writeObjects(providers) })
        #expect(contents.files.isEmpty && contents.links.isEmpty)
        #expect(contents.promises.count == 2)
        withExtendedLifetime(providers) {}
    }

    @Test func promisedFilesArriveOffTheMainThread() async {
        // A browser's picture is a promise, and its file arrives on the receiving queue, not the
        // main thread: the reader mustn't be main-actor isolated.
        let files = PromisedFiles()
        let first = files.reader(for: 0, files: 1), second = files.reader(for: 1, files: 2)
        let a = URL(fileURLWithPath: "/tmp/a.png"), b = URL(fileURLWithPath: "/tmp/b.png"), c = URL(fileURLWithPath: "/tmp/c.png")
        let urls = await withCheckedContinuation { (arrived: CheckedContinuation<[URL], Never>) in
            files.notify { arrived.resume(returning: $0) }
            DispatchQueue.global().async {
                second(b, nil)
                first(a, nil)
                second(c, CocoaError(.fileWriteUnknown))  // a failed file isn't handed over
                second(c, nil)  // more calls than promised files change nothing
            }
        }
        #expect(urls == [a, b])
    }

    // MARK: Paste

    func png() -> Data {
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 2, pixelsHigh: 2, bitsPerSample: 8, samplesPerPixel: 4,
                                   hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        return rep.representation(using: .png, properties: [:])!
    }

    @Test func aCopiedScreenshotIsAPicture() {
        // ⌘⌃⇧4 puts only image data on the pasteboard: no file, no text.
        let data = png()
        let paste = PageDrop.paste(pasteboard { $0.setData(data, forType: .png) }, now: Date(timeIntervalSince1970: 0))
        guard case .picture(let got, let name) = paste else { Issue.record("not a picture: \(paste)"); return }
        #expect(got == data)
        #expect(name.hasPrefix("Pasted Image ") && name.hasSuffix(".png"))
    }

    @Test func aTIFFOnlyPictureBecomesAPNG() {
        let tiff = NSBitmapImageRep(data: png())!.tiffRepresentation!
        guard case .picture(let got, _) = PageDrop.paste(pasteboard { $0.setData(tiff, forType: .tiff) }) else { Issue.record("not a picture"); return }
        #expect(NSBitmapImageRep(data: got) != nil && got.starts(with: [0x89, 0x50, 0x4E, 0x47]))
    }

    @Test func aPictureFromAWebPageIsThePictureNotItsAddress() {
        let data = png()
        let paste = PageDrop.paste(pasteboard { board in
            board.declareTypes([.png, .string], owner: nil)
            board.setData(data, forType: .png)
            board.setString("https://example.com/tile.png", forType: .string)
        })
        guard case .picture = paste else { Issue.record("not a picture: \(paste)"); return }
    }

    @Test func textWithAPictureIsText() {
        // Rich text copied from a page can carry a picture of itself: the words are what's meant.
        let paste = PageDrop.paste(pasteboard { board in
            board.declareTypes([.png, .string], owner: nil)
            board.setData(png(), forType: .png)
            board.setString("Grout the bathroom", forType: .string)
        })
        #expect(paste == .text("Grout the bathroom"))
    }

    @Test func finderFilesPasteAsFiles() throws {
        let a = try file("Tile sample.png")
        #expect(PageDrop.paste(pasteboard { $0.writeObjects([a as NSURL]) }) == .files([a]))
    }

    @Test func plainTextIsText() {
        #expect(PageDrop.paste(pasteboard { $0.setString("hello", forType: .string) }) == .text("hello"))
        #expect(PageDrop.paste(pasteboard { _ in }) == .nothing)
    }
}
