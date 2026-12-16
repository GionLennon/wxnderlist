import AppKit

/// `wx`, carried inside the app (Contents/Helpers/wx): Wxnderlist ▸ Install Command Line Tool… shows
/// the one command that links it into /usr/local/bin, so it stays up to date with the app.
enum CommandLineTool {
    static var path: String { Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/wx").path }

    static var installCommand: String {
        "sudo mkdir -p /usr/local/bin && sudo ln -sf '\(path)' /usr/local/bin/wx"
    }

    static func showInstall() {
        let alert = NSAlert()
        alert.messageText = String(localized: "Install the wx command")
        alert.informativeText = String(localized: """
            wx is Wxnderlist from the terminal: read and add to-dos, and `wx watch` wakes an agent \
            when it has work. Run this once in Terminal (it asks for your password), and it stays up \
            to date with the app:
            """)
        let field = NSTextField(wrappingLabelWithString: installCommand)
        field.font = .monospacedSystemFont(ofSize: NSFont.smallSystemFontSize, weight: .regular)
        field.isSelectable = true
        field.frame = NSRect(x: 0, y: 0, width: 380, height: 54)
        alert.accessoryView = field
        alert.addButton(withTitle: String(localized: "Copy Command"))
        alert.addButton(withTitle: String(localized: "Done"))
        if alert.runModal() == .alertFirstButtonReturn {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(installCommand, forType: .string)
        }
    }
}

extension AppDelegate {
    @objc func installCommandLineTool(_ sender: Any?) { CommandLineTool.showInstall() }
}
