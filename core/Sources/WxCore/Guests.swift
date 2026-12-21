import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Trying it without an account (docs/guests.md).
extension EmailAuth {
    /// A new account with no email. The token is the only way into it.
    public static func tryWithoutAccount(baseURL: URL, device: String?, deviceID: String? = nil) async throws -> (session: DevAuth.Session, email: String) {
        let reply = try await post(baseURL, "api/try", ["device": device, "device_id": deviceID].compactMapValues { $0 })
        guard let token = reply["token"]?.stringValue, let userID = reply["user_id"]?.stringValue else { throw ApiError(status: 500, body: reply) }
        return (DevAuth.Session(token: token, userID: userID), reply["email"]?.stringValue ?? "")
    }
}

extension UserRecord {
    /// No email or Apple ID yet.
    public var isGuest: Bool { email.hasSuffix("@guests.wxnderlist.invalid") }
}

/// The question before an account is deleted: a code by email comes next, except for an account with no email.
public enum DeleteAccountQuestion {
    public static let title = "Delete your account?"
    public static func message(isGuest: Bool) -> String {
        isGuest ? "Your lists and everything in them are deleted. This can't be undone."
            : "Lists you share go to the longest-standing member; everything else is deleted. This can't be undone."
    }
}

extension Store {
    public func me() throws -> UserRecord? {
        guard let id = try currentUserID() else { return nil }
        return try fetch(UserRecord.self, id: id)
    }
}

extension SyncEngine {
    /// Step one of keeping a guest account: emails a code.
    public func requestEmailCode(_ email: String) async throws -> (devCode: String?, message: String?) {
        guard !isOffline else { throw EngineError.offline }
        let reply = try await withNetworkLock { try await transport.request("POST", "/users/\(userID)/email_code", ["email": .string(email)]) }
        return (reply["dev_code"]?.stringValue, reply["message"]?.stringValue)
    }

    /// Step two: the code. The account and everything in it stay.
    public func addEmail(_ email: String, code: String) async throws {
        guard !isOffline else { throw EngineError.offline }
        _ = try await withNetworkLock { try await transport.request("POST", "/users/\(userID)/email", ["email": .string(email), "code": .string(code)]) }
        try await sync()
    }

    /// An Apple ID instead. `secret`: the `AppleAsk`'s. `code`: Apple's authorization code (`EmailAuth.appleSignIn`).
    public func addApple(identityToken: String, secret: String, code: String? = nil, name: String?) async throws {
        guard !isOffline else { throw EngineError.offline }
        var body: [String: JSONValue] = ["identity_token": .string(identityToken), "nonce_secret": .string(secret)]
        if let code { body["authorization_code"] = .string(code) }
        if let name { body["name"] = .string(name) }
        _ = try await withNetworkLock { try await transport.request("POST", "/users/\(userID)/apple", .object(body)) }
        try await sync()
    }
}
