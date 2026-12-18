import Foundation

/// More than one email per account, and linking an Apple ID (Wx.UserEmails on
/// the server). Not synced: Settings asks when it opens.
public struct AccountEmails: Sendable, Equatable {
    public struct Email: Sendable, Equatable, Identifiable {
        public let email: String
        /// The one emails go to.
        public let main: Bool
        public var id: String { email }

        public init(email: String, main: Bool) {
            self.email = email
            self.main = main
        }
    }
    public let emails: [Email]
    public let max: Int
    /// An Apple ID signs in to this account.
    public let apple: Bool

    public var canAdd: Bool { emails.count < max }
    /// The last email can't be removed.
    public var canRemove: Bool { emails.count > 1 }
}

extension SyncEngine {
    public func accountEmails() async throws -> AccountEmails {
        guard !isOffline else { throw EngineError.offline }
        let reply = try await withNetworkLock { try await transport.request("GET", "/users/\(userID)/emails", [:]) }
        let emails = (reply["emails"]?.arrayValue ?? []).compactMap { e -> AccountEmails.Email? in
            guard let address = e["email"]?.stringValue else { return nil }
            return AccountEmails.Email(email: address, main: e["main"]?.boolValue == true)
        }
        return AccountEmails(emails: emails, max: reply["max"]?.intValue ?? 10, apple: reply["apple"]?.boolValue == true)
    }

    /// Emails a link to the new address; it's added once that's opened. Development
    /// servers send the link back (`devLink`), like sign-in codes.
    public func addAccountEmail(_ email: String) async throws -> String? {
        guard !isOffline else { throw EngineError.offline }
        let reply = try await withNetworkLock { try await transport.request("POST", "/users/\(userID)/emails", ["email": .string(email)]) }
        return reply["link"]?.stringValue
    }

    /// Removes an email (never the last). Removing the main one makes the next one main.
    public func removeAccountEmail(_ email: String) async throws {
        guard !isOffline else { throw EngineError.offline }
        _ = try await withNetworkLock { try await transport.request("DELETE", "/users/\(userID)/emails", ["email": .string(email)]) }
        try await sync()
    }

    /// Links an Apple ID: "Sign in with Apple" then finds this account, even with Hide My Email.
    /// `secret`: the `AppleAsk`'s. `code`: Apple's authorization code (`EmailAuth.appleSignIn`).
    public func linkApple(identityToken: String, secret: String, code: String? = nil) async throws {
        guard !isOffline else { throw EngineError.offline }
        var body: [String: JSONValue] = ["identity_token": .string(identityToken), "nonce_secret": .string(secret)]
        if let code { body["authorization_code"] = .string(code) }
        _ = try await withNetworkLock { try await transport.request("POST", "/users/\(userID)/apple_link", .object(body)) }
    }
}
