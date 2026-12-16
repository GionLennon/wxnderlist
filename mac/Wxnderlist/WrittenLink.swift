import AppKit

/// Opening an address someone wrote (a link on a to-do, perhaps from another member of the list).
enum WrittenLink {
    /// Web and mail addresses, and other apps' own (message:, tel:, things:…). Not a file on this
    /// Mac: opening one would start an app or a script that the link's writer picked. Nor a file
    /// server: macOS would connect to it, and could offer it your name and password.
    static func canOpen(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased(), !scheme.isEmpty else { return false }
        // The second is what URL makes of a file: address by number (file:///.file/id=…) with no such file.
        return !url.isFileURL && !["file", "com-apple-unresolvable-file-reference-url", "smb", "cifs", "afp", "nfs", "ftp"].contains(scheme)
    }

    @MainActor static func open(_ address: String) {
        guard let url = URL(string: address), canOpen(url) else { return NSSound.beep() }
        NSWorkspace.shared.open(url)
    }
}
