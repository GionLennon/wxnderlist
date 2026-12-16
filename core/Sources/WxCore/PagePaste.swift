import Foundation

/// What a paste into a page is, from what's on the pasteboard: a picture or files go in as
/// files (like a photo picked or a file chosen), only text is typed. A picture copied from
/// Messages or Photos also carries its file's address as text ("file:///var/mobile/…/PNG
/// image.png"): the picture wins, and a file address alone is that file, never words.
/// A picture copied from a web page carries its web address: the picture wins there too.
public enum PagePaste: Equatable, Sendable {
    case picture
    case files([URL])
    case text(String)
    case nothing

    public static func decide(hasImage: Bool, urls: [URL], text: String?) -> PagePaste {
        let files = urls.filter(\.isFileURL)
        let trimmed = text?.trimmingCharacters(in: .whitespacesAndNewlines)
        let textFile = trimmed.flatMap { t in t.hasPrefix("file://") && !t.contains("\n") ? URL(string: t) : nil }
        let textIsAddress = trimmed.map { LinkRecord.isAddress($0) || textFile != nil } ?? true
        if hasImage, textIsAddress { return .picture }
        if !files.isEmpty { return .files(files) }
        if let textFile { return .files([textFile]) }
        if let text, !text.isEmpty { return .text(text) }
        return hasImage ? .picture : .nothing
    }
}
