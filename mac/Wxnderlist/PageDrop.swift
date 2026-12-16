import AppKit
import WxCore

/// What a drop on the page (or anywhere on the detail) carries, read from its pasteboard the
/// way each app puts it there, and putting it on the page:
/// - Finder: file URLs. They go on the page as files.
/// - Photos, a Mail attachment, a picture from Safari: file promises (no file yet). Each is
///   received into a folder of its own, then goes on the page as a file.
/// - Safari's address, a link, a Mail message: a URL (https:, message:…). It becomes a link block
///   (a Mail message named by its subject).
/// - Items dragged from the list: linked to the page's item (they show under the page as related).
/// - Plain text: nothing here (the page's text view types it in where it's dropped).
enum PageDrop {
    struct Contents {
        var items: [String] = []
        var files: [URL] = []
        var promises: [NSFilePromiseReceiver] = []
        var links: [URL] = []
        var isEmpty: Bool { items.isEmpty && files.isEmpty && promises.isEmpty && links.isEmpty }
    }

    /// The drag operation a drop target answers: a list item links, anything else copies.
    static func operation(_ pasteboard: NSPasteboard) -> NSDragOperation {
        let contents = read(pasteboard)
        return contents.isEmpty ? [] : contents.items.isEmpty ? .copy : .link
    }

    /// The pasteboard types a drop target takes for this.
    static var types: [NSPasteboard.PasteboardType] { [.wxTasks, .fileURL, .URL] + NSFilePromiseReceiver.readableDraggedTypes.map { NSPasteboard.PasteboardType($0) } }

    /// Files first (an app that gives both a file and its address means the file), then
    /// promised files, then addresses.
    static func read(_ pasteboard: NSPasteboard) -> Contents {
        var contents = Contents()
        // A row from the list (it carries its title as text too: that's not typed in).
        contents.items = pasteboard.pasteboardItems?.compactMap { $0.string(forType: .wxTasks) } ?? []
        if !contents.items.isEmpty { return contents }
        contents.files = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        if !contents.files.isEmpty { return contents }
        contents.promises = pasteboard.readObjects(forClasses: [NSFilePromiseReceiver.self], options: nil) as? [NSFilePromiseReceiver] ?? []
        if !contents.promises.isEmpty { return contents }
        contents.links = (pasteboard.readObjects(forClasses: [NSURL.self], options: nil) as? [URL] ?? [])
            .filter { !$0.isFileURL && LinkRecord.isAddress($0.absoluteString) }
        return contents
    }

    /// What a paste on the page is. Files copied in Finder go in as files; a picture (a screenshot
    /// copied with ⌃, an image copied from a page or Preview) goes in as a file of its own; text is
    /// typed in. A picture copied from a web page carries its address as text: the picture wins.
    enum Paste: Equatable {
        case files([URL])
        case picture(Data, name: String)
        case text(String)
        case nothing
    }

    static func paste(_ pasteboard: NSPasteboard, now: Date = .now) -> Paste {
        let files = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        if !files.isEmpty { return .files(files) }
        let text = pasteboard.string(forType: .string)
        if text == nil || text.map({ LinkRecord.isAddress($0.trimmingCharacters(in: .whitespacesAndNewlines)) }) == true,
           let png = pasteboard.data(forType: .png) ?? pasteboard.data(forType: .tiff).flatMap({ NSBitmapImageRep(data: $0)?.representation(using: .png, properties: [:]) }) {
            let when = now.formatted(.dateTime.month(.abbreviated).day().hour().minute()).replacingOccurrences(of: ":", with: ".")
            return .picture(png, name: "Pasted Image \(when).png")
        }
        if let text { return .text(text) }
        return .nothing
    }

    /// A pasted picture kept as a file where the upload reads it at sync time, in a folder of its
    /// own so the name stays (like a scan from the iPhone).
    static func keep(_ data: Data, name: String) -> URL? {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Uploads").appendingPathComponent(UUIDv7.generate())
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent(name)
        return (try? data.write(to: url)) != nil ? url : nil
    }

    /// Puts what's dropped on the page at `index` (nil: the cursor, or the end). False: nothing to put.
    @MainActor
    static func perform(_ pasteboard: NSPasteboard, on editor: PageEditor, at index: Int?) -> Bool {
        let contents = read(pasteboard)
        if !contents.items.isEmpty {
            let page = editor.taskID
            let others = contents.items.filter { $0 != page }
            guard !others.isEmpty else { return false }
            editor.model.perform { engine in
                for other in others { _ = try await engine.linkItems(page, other) }
            }
            return true
        } else if !contents.files.isEmpty {
            editor.embedFiles(contents.files, at: index)
        } else if !contents.promises.isEmpty {
            receive(contents.promises) { [weak editor] urls in editor?.embedFiles(urls, at: nil) }
        } else {
            for url in contents.links {
                let mail = url.scheme == "message" ? MailDrop.item(for: url) : nil
                editor.embedLink(url.absoluteString, title: mail?.linkTitle, at: index)
            }
        }
        return !contents.isEmpty
    }

    /// Receives promised files, each into a new folder (two promises may have one name), and
    /// hands over the ones that arrived, in order, on the main queue.
    static func receive(_ promises: [NSFilePromiseReceiver], into folder: URL? = nil, then done: @escaping @MainActor @Sendable ([URL]) -> Void) {
        let base = folder ?? FileManager.default.temporaryDirectory.appendingPathComponent("Wx drops", isDirectory: true)
        let queue = OperationQueue()
        queue.maxConcurrentOperationCount = 1  // the reader calls one at a time
        let arrivals = PromisedFiles()
        for (i, promise) in promises.enumerated() {
            let into = base.appendingPathComponent(UUID().uuidString, isDirectory: true)
            try? FileManager.default.createDirectory(at: into, withIntermediateDirectories: true)
            promise.receivePromisedFiles(atDestination: into, options: [:], operationQueue: queue,
                                         reader: arrivals.reader(for: i, files: max(promise.fileTypes.count, 1)))
        }
        arrivals.notify(done)
    }
}

/// Promised files as they arrive. The reader runs on the receiving queue, never the main thread,
/// so nothing here is main-actor isolated: the app's default isolation is the main actor, and a
/// reader written inline in `receive` would be too, and calling it off the main thread traps.
nonisolated final class PromisedFiles: @unchecked Sendable {
    private let lock = NSLock()
    private let group = DispatchGroup()
    private var arrived: [(index: Int, url: URL)] = []
    private var left: [Int: Int] = [:]

    /// The reader for promise `index`, which promises `files` files. It's called once per file
    /// (failed or not), from any thread; a call past the promised count changes nothing.
    func reader(for index: Int, files: Int) -> @Sendable (URL, (any Error)?) -> Void {
        lock.withLock { left[index] = files }
        for _ in 0..<files { group.enter() }
        return { [self] url, error in
            let leaves = lock.withLock { () -> Bool in
                guard let n = left[index], n > 0 else { return false }
                left[index] = n - 1
                if error == nil { arrived.append((index, url)) }
                return true
            }
            if leaves { group.leave() }
        }
    }

    /// The files that arrived, in promise order (a promise's own files in the order they came).
    var urls: [URL] {
        lock.withLock { arrived.enumerated().sorted { ($0.element.index, $0.offset) < ($1.element.index, $1.offset) }.map(\.element.url) }
    }

    /// Calls `done` on the main queue with what arrived, once every reader has been called.
    func notify(_ done: @escaping @MainActor @Sendable ([URL]) -> Void) {
        group.notify(queue: .main) { [self] in
            let urls = self.urls
            MainActor.assumeIsolated { done(urls) }
        }
    }
}
