import CoreImage.CIFilterBuiltins
import SwiftUI
import WxCore

/// A sign-in link opened in the app (`SignInLink` in WxCore): what's showing about it.
/// Nothing signs in without a yes, and nothing leaves the account that's signed in until
/// its changes are sent and the link has worked (`EmailAuth.signIn(with:device:leaving:send:)`).
enum SignInLinkStep: Equatable {
    /// Asking the server whose link it is. `shown` once that takes a moment.
    case looking(SignInLink, shown: Bool)
    case asking(SignInLink, email: String, SignInLinkQuestion)
    case working(SignInLink)
    case problem(String)
}

extension AppState {
    /// Every link handed to the app (onOpenURL). Sign-in links work signed in or out.
    func open(url: URL) {
        if SignInLink.isSignIn(url) { open(signInLink: url.absoluteString) } else { session?.handle(url: url) }
    }

    func open(signInLink text: String) {
        // One already signing in finishes first.
        if case .working? = signInLink { return }
        guard let link = SignInLink(text) else { return signInLink = .problem(SignInLink.unreadable) }
        signInLink = .looking(link, shown: false)
        Task {
            try? await Task.sleep(for: .milliseconds(700))
            if signInLink == .looking(link, shown: false) { signInLink = .looking(link, shown: true) }
        }
        Task {
            let next: SignInLinkStep
            do {
                let email = try await EmailAuth.email(of: link)
                next = .asking(link, email: email, SignInLinkQuestion(link, email: email, current: session.map(Self.account)))
            } catch {
                next = .problem(link.describe(error))
            }
            // Cancelled, or another link since.
            if case .looking(link, _)? = signInLink { signInLink = next }
        }
    }

    private static func account(_ session: Session) -> SignInLinkAccount {
        SignInLinkAccount(server: session.account.server, emails: [session.email, session.account.email] + (session.accountEmails?.emails.map(\.email) ?? []), isGuest: session.isGuest)
    }

    /// The question's yes.
    func useSignInLink() {
        guard case .asking(let link, _, let question)? = signInLink, question.button != nil else { return }
        signInLink = .working(link)
        // What's being typed is saved as when leaving the field.
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        let old = session
        Task {
            // Long enough for it to be in the store; what isn't by then is sent by the second send.
            try? await Task.sleep(for: .milliseconds(300))
            do {
                let signedIn = try await EmailAuth.signIn(with: link, device: ThisDevice.name, deviceID: ThisDevice.id, leaving: old?.account.server,
                                                         send: { await old?.sendEverything() ?? true })
                signInLink = nil
                if let old {
                    await old.stop()
                    await signOut()
                }
                try self.signedIn(Account(server: link.server, email: signedIn.email ?? "", token: signedIn.session.token, userID: signedIn.session.userID),
                                  askName: signedIn.newAccount ? signedIn.suggestedName : nil)
            } catch {
                signInLink = .problem(link.describe(error))
            }
        }
    }
}

extension Session {
    /// A guest's question said their lists are lost: there's nothing to keep them from.
    func sendEverything() async -> Bool {
        if isGuest { return true }
        return await coordinator.sendEverything()
    }
}

/// Draws `AppState.signInLink` as an alert over whatever is on screen: a link can open with a
/// sheet up (Settings, a to-do's history), where an alert of the root view wouldn't show.
@MainActor enum SignInLinkAlert {
    private static weak var shown: UIAlertController?

    static func draw(_ step: SignInLinkStep?, _ app: AppState) {
        let alert = step.flatMap { make($0, app) }
        guard let old = shown else { return present(alert) }
        shown = nil
        old.dismiss(animated: false) { present(alert) }
    }

    private static func present(_ alert: UIAlertController?) {
        guard let alert else { return }
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        var top = (scenes.first { $0.activationState == .foregroundActive } ?? scenes.first)?.keyWindow?.rootViewController
        while let next = top?.presentedViewController, !next.isBeingDismissed { top = next }
        shown = alert
        top?.present(alert, animated: !Automation.noAnimations)
    }

    private static func make(_ step: SignInLinkStep, _ app: AppState) -> UIAlertController? {
        func alert(_ title: String, _ message: String?) -> UIAlertController { UIAlertController(title: title, message: message, preferredStyle: .alert) }
        func close(_ title: String, _ style: UIAlertAction.Style) -> UIAlertAction {
            UIAlertAction(title: title, style: style) { _ in shown = nil; app.signInLink = nil }
        }
        switch step {
        case .looking(_, shown: false): return nil
        case .looking(let link, shown: true):
            let a = alert(String(localized: "Opening the sign-in link…"), link.serverName)
            a.addAction(close(String(localized: "Cancel"), .cancel))
            return a
        case .asking(_, _, let q):
            let a = alert(q.title, q.message)
            a.addAction(close(q.button == nil ? "OK" : String(localized: "Cancel"), .cancel))
            if let button = q.button {
                let go = UIAlertAction(title: button, style: q.destructive ? .destructive : .default) { _ in shown = nil; app.useSignInLink() }
                a.addAction(go)
                if !q.destructive { a.preferredAction = go }
            }
            return a
        case .working(let link): return alert(String(localized: "Signing in…"), link.serverName)
        case .problem(let message):
            let a = alert(String(localized: "Couldn’t sign in with that link"), message)
            a.addAction(close("OK", .cancel))
            return a
        }
    }
}

// MARK: - Settings ▸ Account ▸ Add a Device

/// A link to sign in on another device, as a QR code and to copy or share, and a code for an
/// app or `wx` without a camera. Made as it opens; one use ends them all.
struct AddDeviceView: View {
    @Environment(Session.self) var session
    /// What was made (until you leave the page), or why there isn't one.
    @State private var made: NewDevice?
    @State private var problem: String?
    @State private var asking = false

    var body: some View {
        Form {
            Section {
                if let link = made?.link {
                    if let qr = QRCode.image(link) {
                        Image(uiImage: qr).interpolation(.none).resizable().scaledToFit()
                            .frame(maxWidth: 220).padding(14)
                            .background(.white, in: RoundedRectangle(cornerRadius: 10))
                            .frame(maxWidth: .infinity)
                            .accessibilityLabel("QR code of the sign-in link")
                    }
                    if let url = URL(string: link) { ShareLink("Share the Link", item: url) }
                }
                if let made {
                    LabeledContent("Code") {
                        Text(made.code).font(.title3.monospacedDigit().weight(.semibold)).foregroundStyle(.primary).textSelection(.enabled)
                    }
                }
                if let problem { Text(problem).foregroundStyle(.red) }
                Button(asking ? "Making a Link…" : "Make a New Link") { Task { await ask() } }
                    .disabled(asking)
            } footer: {
                if made?.link != nil {
                    Text("Scan it with the other device's camera, or open the link there. Or sign in there with \(session.email) and the code. It signs in to your account. It can be used once and expires after 15 minutes.")
                } else if made != nil {
                    Text("On the other device, sign in with \(session.email) and enter the code. It can be used once and expires after 15 minutes.")
                } else {
                    Text("Sign in on another phone, tablet or computer with a QR code or a link.")
                }
            }
        }
        .navigationTitle("Add a Device")
        .navigationBarTitleDisplayMode(.inline)
        .task { if made == nil { await ask() } }
    }

    func ask() async {
        asking = true
        defer { asking = false }
        do {
            made = try await session.engine.addDevice()
            problem = nil
        } catch {
            made = nil
            problem = (error as? ApiError)?.message ?? String(localized: "Needs a connection to the server.")
        }
    }
}

/// A QR code drawn on this device.
enum QRCode {
    static func image(_ text: String) -> UIImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        guard let output = filter.outputImage, let drawn = CIContext().createCGImage(output, from: output.extent) else { return nil }
        return UIImage(cgImage: drawn)
    }
}
