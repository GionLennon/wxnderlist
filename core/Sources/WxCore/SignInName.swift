import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// A sign-in's reply: the session, and whether this is a new account whose name is
/// only a guess. Then (and only then) the app asks once, "What should we call you?",
/// prefilled with `name`; an existing account is never asked.
public struct SignedIn: Sendable {
    public let session: DevAuth.Session
    /// Apple's sign-ins say which address the account has; an emailed code's reply doesn't.
    public let email: String?
    /// A new account whose name the server guessed (the email's local part): ask for one.
    /// False from servers older than the name step (they named it at the code step).
    public let newAccount: Bool
    /// The account's name as the server has it (the guess, for a new account). Nil from older servers.
    public let name: String?

    public init(session: DevAuth.Session, email: String? = nil, newAccount: Bool = false, name: String? = nil) {
        self.session = session
        self.email = email
        self.newAccount = newAccount
        self.name = name
    }

    /// From `POST /api/sign_in/verify`, `/api/sign_in/apple` or `/api/sign_in/apple/web`.
    public init(reply: JSONValue) throws {
        guard let token = reply["token"]?.stringValue, let userID = reply["user_id"]?.stringValue else { throw ApiError(status: 500, body: reply) }
        self.init(
            session: DevAuth.Session(token: token, userID: userID),
            email: reply["email"]?.stringValue,
            newAccount: reply["new_account"]?.boolValue == true,
            name: reply["name"]?.stringValue)
    }

    /// What the name step's field starts with: the server's name for the account when it
    /// reads as a name (SignInName.guess), else nothing (the field shows a placeholder).
    public var suggestedName: String { SignInName.guess(name ?? "") ?? "" }
}

/// The name step's decisions, kept out of the views.
public enum SignInName {
    /// A plausible name from an email address (or a name the server keeps), or nil when it
    /// looks machine-made: letters only, one to three words split at ".", "_" or spaces, each
    /// starting with a capital (a hyphen stays inside a word). Digits, plus tags, very short or
    /// vowel-less words, role and device words, and Apple's private relay addresses give nil.
    /// The same rule as the server's Wx.SignInName (fixtures/sign_in_name.json).
    public static func guess(_ input: String) -> String? {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = text.split(separator: "@", maxSplits: 1, omittingEmptySubsequences: false)
        if parts.count == 2, parts[1].lowercased() == "privaterelay.appleid.com" { return nil }
        let local = String(parts.first ?? "")
        let words = local.split(omittingEmptySubsequences: false) { $0 == "." || $0 == "_" || $0 == " " }.map(String.init)
        guard !local.isEmpty, (1...3).contains(words.count) else { return nil }
        for word in words {
            guard !word.isEmpty, word.count <= 20, !word.hasPrefix("-"), !word.hasSuffix("-"),
                  word.allSatisfy({ $0.isLetter || $0 == "-" }), !roleWords.contains(word.lowercased()) else { return nil }
            let lower = word.lowercased()
            if lower.allSatisfy(\.isASCII), lower.count >= 4, !lower.contains(where: { "aeiouy".contains($0) }) { return nil }
        }
        guard words.contains(where: { $0.count >= 2 }) else { return nil }
        return words.map { word in
            word.split(separator: "-", omittingEmptySubsequences: false).map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined(separator: "-")
        }.joined(separator: " ")
    }

    /// Addresses for a role or a device, not a person ("info@", "ann.iphone@").
    static let roleWords: Set<String> = [
        "account", "accounts", "admin", "android", "billing", "contact", "dev", "email", "hello", "help", "hi", "inbox",
        "info", "ipad", "iphone", "mac", "mail", "me", "news", "noreply", "office", "phone", "postmaster", "reply",
        "root", "sales", "service", "support", "team", "test", "user", "web", "webmaster",
    ]

    /// What Continue saves: nil (save nothing, the guess stays) for a blank field or the guess unchanged.
    public static func toSave(typed: String, guess: String?) -> String? {
        let name = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty || name == guess ? nil : name
    }
}

extension EmailAuth {
    /// Step two of signing in with an email: the code for a session. No name: a new account
    /// says so (`newAccount`), and the app asks for one after. `deviceID`: the app's own
    /// (`DeviceID`), so signing in again on this device replaces its last sign-in.
    public static func verifyCode(baseURL: URL, email: String, code: String, device: String? = nil, deviceID: String? = nil) async throws -> SignedIn {
        var body = ["email": email, "code": code]
        if let device { body["device"] = device }
        if let deviceID { body["device_id"] = deviceID }
        return try SignedIn(reply: try await post(baseURL, "api/sign_in/verify", body))
    }

    /// Sign in with Apple. `name`: the one Apple gave (only the first time); without it,
    /// a new account says so (`newAccount`) and the app asks. `secret`: the `AppleAsk`'s. `code`:
    /// Apple's authorization code, so deleting the account can revoke the sign-in (Wx.AppleTokens).
    public static func appleSignIn(baseURL: URL, identityToken: String, secret: String, code: String? = nil, name: String? = nil, device: String? = nil, deviceID: String? = nil) async throws -> SignedIn {
        var body = ["identity_token": identityToken, "nonce_secret": secret]
        if let code { body["authorization_code"] = code }
        if let name, !name.isEmpty { body["name"] = name }
        if let device { body["device"] = device }
        if let deviceID { body["device_id"] = deviceID }
        return try SignedIn(reply: try await post(baseURL, "api/sign_in/apple", body))
    }
}

extension SyncEngine {
    /// The name step's Continue, moments after signing in: the account's own row may not have
    /// arrived yet (the first sync), so it syncs first rather than fail to find it.
    public func renameNewAccount(to name: String) async throws {
        if try store.fetch(UserRecord.self, id: userID) == nil { try await sync() }
        try rename(to: name)
    }
}
