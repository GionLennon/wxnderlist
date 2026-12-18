import Foundation

/// A link that signs in: what a sign-in link's page gives the app to open
/// (`wxnderlist://sign-in?server=…&token=…`), or the page's own address
/// (`https://<server>/sign_in/<token>`, for `wx login --link`).
/// fixtures/sign_in_links.json; the server builds them (`Wx.SignInLink`).
///
/// Anyone can make one and send it, so reading is strict: only http and https, and only a
/// plain host with perhaps a port, so what's shown is the server that's signed in to.
/// Nothing signs in without a yes (`SignInLinkQuestion`).
public struct SignInLink: Equatable, Sendable {
    /// The server's address: lowercase, no default port, no slash at the end.
    public let server: String
    /// The link's own token, or the ticket its page gave the app. Never shown or logged.
    public let token: String
    /// The server as it's shown: its host, and its port when there is one.
    public let serverName: String

    public var url: URL { URL(string: server)! }

    public init?(_ text: String) {
        var s = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("<"), s.hasSuffix(">") { s = String(s.dropFirst().dropLast()) }
        guard let parts = URLComponents(string: s), let scheme = parts.scheme?.lowercased() else { return nil }
        let address: String, token: String
        if TaskLink.schemes.contains(scheme) {
            guard parts.host?.lowercased() == "sign-in", ["", "/"].contains(parts.path) else { return nil }
            // One of each: with two, what's shown and what's used could differ.
            func only(_ name: String) -> String? {
                let values = (parts.queryItems ?? []).filter { $0.name == name }
                return values.count == 1 ? values[0].value : nil
            }
            guard let server = only("server"), let given = only("token") else { return nil }
            (address, token) = (server, given)
        } else {
            let path = parts.path.split(separator: "/", omittingEmptySubsequences: true)
            guard path.count == 2, path[0] == "sign_in", let end = s.range(of: "/sign_in/") else { return nil }
            (address, token) = (String(s[..<end.lowerBound]), String(path[1]))
        }
        guard token.wholeMatch(of: /[A-Za-z0-9_.\-]{20,1000}/) != nil, let read = ServerAddress(address) else { return nil }
        self.server = read.string
        self.token = token
        serverName = read.name
    }

    /// Whether `url` is the kind of link the apps open for this, good or not.
    public static func isSignIn(_ url: URL) -> Bool {
        TaskLink.schemes.contains(url.scheme?.lowercased() ?? "") && url.host()?.lowercased() == "sign-in"
    }

    /// What to say when a link can't be used.
    public static let unreadable = String(localized: "That sign-in link isn't complete. Open it again from where you got it.")

    /// What went wrong, in plain words, naming the server.
    public func describe(_ error: Error) -> String {
        switch error {
        case let problem as Problem: return problem.words(serverName)
        case let api as ApiError where api.body["error"]?.stringValue == "expired":
            return String(localized: "That sign-in link has expired or was already used. Go back to the page it was on and try again, or ask for a new link.")
        // A server from before sign-in links worked in the apps has no such request.
        case let api as ApiError where api.status == 401 || api.status == 404:
            return String(localized: "\(serverName) can't sign in apps with a link. Sign in with your email and a code.")
        case let api as ApiError: return UserFacingError.words(for: api)
        default: return String(localized: "Couldn't reach \(serverName): \(error.localizedDescription)")
        }
    }

    public enum Problem: Error, Equatable {
        /// The server answered with something that isn't an email address.
        case oddAnswer
        /// The account signed in now has changes its server doesn't have yet. Nothing changed.
        case unsentChanges(server: String)
        /// The same, found after the link was used.
        case lateChanges(server: String)

        func words(_ name: String) -> String {
            switch self {
            case .oddAnswer:
                String(localized: "\(name) didn't answer like a Wxnderlist server.")
            case .unsentChanges(let server):
                String(localized: "Some of your changes haven't reached \(server) yet, so you're still signed in there. Connect to the internet and open the link again. To leave them behind, sign out first.")
            case .lateChanges(let server):
                String(localized: "Some of your changes haven't reached \(server) yet, so you're still signed in there. Connect to the internet, then get a new link: this one is used up.")
            }
        }
    }
}

/// The account an app is signed in to when a sign-in link opens.
public struct SignInLinkAccount: Equatable, Sendable {
    public let server: String
    /// Every address it's known by.
    public let emails: [String]
    public let isGuest: Bool

    public init(server: String, emails: [String], isGuest: Bool) {
        self.server = server
        self.emails = emails.filter { !$0.isEmpty }
        self.isGuest = isGuest
    }

    var name: String { SignInLinkAccount.name(of: server) }
    static func name(of server: String) -> String {
        guard let url = URL(string: server), let host = url.host() else { return server }
        return url.port.map { "\(host):\($0)" } ?? host
    }
}

/// What an app asks when a sign-in link opens: always before it signs in, and before it
/// leaves the account it's signed in to. The server and the email are always there whole:
/// an iPhone cuts an alert's title after two lines, so a long one goes in the message.
public struct SignInLinkQuestion: Equatable, Sendable {
    public let title: String
    public let message: String
    /// The button that goes on; nil when there's nothing to do (already signed in there).
    public let button: String?
    /// Going on deletes something for good.
    public let destructive: Bool

    public init(_ link: SignInLink, email: String, current: SignInLinkAccount?) {
        let who = email.hasSuffix(".invalid") ? String(localized: "your account there") : email
        guard let current else {
            let ask = String(localized: "Sign in to \(link.serverName) as \(who)?")
            let fits = ask.count <= Self.titleFits
            title = fits ? ask : String(localized: "Sign in with this link?")
            message = fits ? Self.care : ask + "\n\n" + Self.care
            button = String(localized: "Sign In")
            destructive = false
            return
        }
        let same = SignInLinkAccount.name(of: current.server).lowercased() == link.serverName
            && current.emails.contains { $0.lowercased() == email.lowercased() }
        if same {
            title = String(localized: "You're already signed in")
            message = String(localized: "This is \(who) on \(link.serverName). The link still works, on another device or in a browser.")
            button = nil
            destructive = false
            return
        }
        title = String(localized: "Switch accounts?")
        let to = String(localized: "The link signs in to \(link.serverName) as \(who).") + "\n\n"
        if current.isGuest {
            message = to + String(localized: "You're trying Wxnderlist without an account, so there's no way back to the lists you have now: they're lost. To keep them, cancel and add your email in Settings first.")
            button = String(localized: "Lose Them and Sign In")
        } else {
            message = to + String(localized: "You're signed in to \(current.name) as \(current.emails.first ?? ""). Your changes are sent there first, then you're signed out of it here.") + " " + Self.care
            button = String(localized: "Sign Out and Switch")
        }
        destructive = current.isGuest
    }

    /// A link can come from anyone.
    static let titleFits = 50
    static let care = String(localized: "Only go on if you asked for this link, or know who sent it.")
}

extension SyncCoordinator {
    /// Sends every change not sent yet: whether the server has them all now. A few tries,
    /// for changes made while one was under way.
    public func sendEverything() async -> Bool {
        for _ in 0..<3 {
            if (try? engine.store.hasPending()) == false { return true }
            await syncNow()
        }
        return (try? engine.store.hasPending()) == false
    }
}

extension EmailAuth {
    /// Whose sign-in link it is, without using it up.
    public static func email(of link: SignInLink) async throws -> String {
        let reply = try await post(link.url, "api/sign_in/link/check", ["token": link.token], timeout: 15)
        guard let email = reply["email"]?.stringValue, plausible(email) else { throw SignInLink.Problem.oddAnswer }
        return email
    }

    /// Uses the link: signs this device in.
    public static func signIn(with link: SignInLink, device: String, deviceID: String? = nil) async throws -> SignedIn {
        try SignedIn(reply: await post(link.url, "api/sign_in/link", ["token": link.token, "device": device, "device_id": deviceID].compactMapValues { $0 }))
    }

    /// Signs in with the link from an app that may be signed in already. `send` sends that
    /// account's changes and says whether its server has them all; nil when signed out.
    /// Throws with nothing lost: the app leaves its account only after this returns.
    /// Runs where it's called, and so does `send`: the apps' accounts live on the main actor.
    public nonisolated(nonsending) static func signIn(
        with link: SignInLink, device: String, deviceID: String? = nil, leaving server: String?, send: nonisolated(nonsending) () async -> Bool,
        exchange: (SignInLink, String, String?) async throws -> SignedIn = { try await signIn(with: $0, device: $1, deviceID: $2) },
        undo: (SignInLink, SignedIn) async -> Void = { try? await signOut(baseURL: $0.url, token: $1.session.token) }
    ) async throws -> SignedIn {
        let name = server.map(SignInLinkAccount.name(of:))
        // Before the link is used, so it still works after a no.
        if let name, await !send() { throw SignInLink.Problem.unsentChanges(server: name) }
        let signedIn = try await exchange(link, device, deviceID)
        // Anything written meanwhile.
        if let name, await !send() {
            await undo(link, signedIn)
            throw SignInLink.Problem.lateChanges(server: name)
        }
        return signedIn
    }

    /// An email as it can be shown in a question: any server can answer, with any text.
    static func plausible(_ email: String) -> Bool {
        email.count <= 254 && email.wholeMatch(of: /[^\s@]+@[^\s@]+/) != nil
            && email.unicodeScalars.allSatisfy { ![.control, .format, .lineSeparator, .paragraphSeparator, .privateUse, .unassigned].contains($0.properties.generalCategory) }
    }
}
