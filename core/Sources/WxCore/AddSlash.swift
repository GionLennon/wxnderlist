import Foundation

/// "/" typed first in a list's add field: the choices that match what follows it, as the page's
/// "/" menu does. The list narrows as you type ("/pa": Page) and goes once a space follows the
/// word ("/page Packing"), so a command typed in full is read by `MixedAdd` as it is.
public enum AddSlash: String, CaseIterable, Sendable {
    case todo, page, photo, camera, scan, file

    /// The word that matches it after the "/" (so does the start of any word of its title).
    public var word: String {
        switch self {
        case .todo: "todo"
        case .page: "page"
        case .photo: "photo"
        case .camera: "camera"
        case .scan: "scan"
        case .file: "file"
        }
    }

    public var title: String {
        switch self {
        case .todo: String(localized: "To-do")
        case .page: String(localized: "Page")
        case .photo: String(localized: "Photo Library")
        case .camera: String(localized: "Take Photo")
        case .scan: String(localized: "Scan Document")
        case .file: String(localized: "Choose File")
        }
    }

    /// What a choice leaves in the field: a command to go on typing after, or nothing (it opens a picker).
    public var typed: String {
        switch self {
        case .todo: "/todo "
        case .page: "/page "
        default: ""
        }
    }

    /// The choices for what's in the field, of those offered (`among`: a device without a camera
    /// leaves it out); nil when no list shows: not "/" first, or a space or anything but letters after the word.
    public static func matching(_ text: String, among offered: [AddSlash] = AddSlash.allCases) -> [AddSlash]? {
        guard text.hasPrefix("/") else { return nil }
        let query = text.dropFirst().lowercased()
        guard query.allSatisfy({ $0.isLetter || $0 == "-" }) else { return nil }
        return offered.filter { choice in
            query.isEmpty || choice.word.hasPrefix(query)
                || choice.title.lowercased().split(separator: " ").contains { $0.hasPrefix(query) }
        }
    }
}
