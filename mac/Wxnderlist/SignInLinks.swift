import AppKit
import CoreImage.CIFilterBuiltins
import WxCore

/// A sign-in link opened in the app (`SignInLink` in WxCore). It asks before it signs in, and
/// before it leaves the account that's signed in, whose changes are sent first
/// (`EmailAuth.signIn(with:device:leaving:send:)`).
extension AppDelegate {
    func open(signInLink text: String) {
        // One at a time: a second one while the first asks or signs in is let go.
        guard !openingSignInLink else { return }
        guard let link = SignInLink(text) else { return Self.say(SignInLink.unreadable) }
        openingSignInLink = true
        Task {
            defer { openingSignInLink = false }
            do {
                let email = try await EmailAuth.email(of: link)
                guard ask(SignInLinkQuestion(link, email: email, current: signInLinkAccount)) else { return }
                // What's being typed is saved, as when leaving the field.
                for window in NSApp.windows { window.makeFirstResponder(nil) }
                let old = model
                let guest = signInLinkAccount?.isGuest == true
                let signedIn = try await EmailAuth.signIn(with: link, device: Host.current().localizedName ?? "Mac", leaving: old?.account.server) {
                    guard let old, !guest else { return true }
                    for _ in 0..<40 where Deferred.count > 0 { try? await Task.sleep(for: .milliseconds(50)) }
                    return await old.coordinator.sendEverything()
                }
                await finish(link, email: email, signedIn)
            } catch {
                Self.say(link.describe(error))
            }
        }
    }

    private var signInLinkAccount: SignInLinkAccount? {
        guard let model else { return nil }
        let me = (try? model.store.me()) ?? nil
        return SignInLinkAccount(server: model.account.server, emails: [me?.email ?? "", model.account.email], isGuest: me?.isGuest == true)
    }

    private func finish(_ link: SignInLink, email: String, _ signedIn: SignedIn) async {
        let account = Account(server: link.server, email: signedIn.email ?? email, token: signedIn.session.token, userID: signedIn.session.userID)
        if model != nil { await forgetAccount() }
        do { try account.save() } catch { return Self.say(error.localizedDescription) }
        if signedIn.newAccount {
            // Its name, asked in the sign-in window as always.
            if signInWindow == nil { showSignIn() }
            signInWindow?.signedIn(account, askName: signedIn.suggestedName)
        } else {
            signInWindow?.close()
            signInWindow = nil
            open(account)
        }
    }

    /// True for the question's own button.
    private func ask(_ question: SignInLinkQuestion) -> Bool {
        NSApp.activate()
        let alert = NSAlert()
        alert.messageText = question.title
        alert.informativeText = question.message
        guard let button = question.button else {
            alert.addButton(withTitle: String(localized: "OK"))
            alert.runModal()
            return false
        }
        let go = alert.addButton(withTitle: button)
        let cancel = alert.addButton(withTitle: String(localized: "Cancel"))
        if question.destructive {
            go.hasDestructiveAction = true
            go.keyEquivalent = ""
            cancel.keyEquivalent = "\r"
        }
        return alert.runModal() == .alertFirstButtonReturn
    }

    private static func say(_ message: String) {
        NSApp.activate()
        let alert = NSAlert()
        alert.messageText = String(localized: "Couldn’t sign in with that link")
        alert.informativeText = message
        alert.runModal()
    }
}

/// A QR code drawn on this Mac.
enum QRCode {
    static func image(_ text: String, side: CGFloat) -> NSImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        guard let output = filter.outputImage else { return nil }
        // Whole pixels per square, so its edges stay sharp.
        let scale = max(1, (side * 2 / output.extent.width).rounded(.down))
        let drawn = output.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        guard let cg = CIContext().createCGImage(drawn, from: drawn.extent) else { return nil }
        return NSImage(cgImage: cg, size: NSSize(width: side, height: side))
    }
}
