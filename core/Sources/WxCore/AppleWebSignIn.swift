#if canImport(CryptoKit)
import CryptoKit
import Foundation
import Security

/// One use of Apple's own sign-in, tied to the server it's for: `nonce` goes in the request to
/// Apple, which signs it into the token, and `secret` goes to the server with the token. The
/// server works out the nonce from its own name (fixtures/apple_nonce.json), so a token given
/// to one server is no use at another.
public struct AppleAsk: Equatable, Sendable {
    public let secret: String
    public let nonce: String

    public init(server: String) {
        self.init(server: server, secret: EmailAuth.randomSecret())
    }

    init(server: String, secret: String) {
        let host = URLComponents(string: server)?.host?.lowercased() ?? ""
        self.secret = secret
        nonce = SHA256.hash(data: Data("\(host)\n\(secret)".utf8)).map { String(format: "%02x", $0) }.joined()
    }
}

extension EmailAuth {
    /// Apple's web sign-in, for apps that can't use the built-in kind (the Mac download).
    /// `start` is the page to open in a sign-in sheet; it ends at `wxnderlist://apple-sign-in?code=…`
    /// (or `?error=…`). `verifier` is the secret that makes the code work: keep it until `finishAppleWebSignIn`.
    public static func startAppleWeb(baseURL: URL, device: String) -> (start: URL, verifier: String) {
        let verifier = randomSecret()
        let challenge = base64URL(Data(SHA256.hash(data: Data(verifier.utf8))))
        var components = URLComponents(url: baseURL.appendingPathComponent("auth/apple"), resolvingAgainstBaseURL: false)!
        components.queryItems = [URLQueryItem(name: "challenge", value: challenge), URLQueryItem(name: "device", value: device)]
        return (components.url!, verifier)
    }

    /// The code from the sign-in sheet, and the verifier from `startAppleWeb`, for a device token; and
    /// whether it's a new account to ask a name for (`SignedIn.newAccount`).
    public static func finishAppleWebSignIn(baseURL: URL, code: String, verifier: String, deviceID: String? = nil) async throws -> SignedIn {
        try SignedIn(reply: try await post(baseURL, "api/sign_in/apple/web", ["code": code, "verifier": verifier, "device_id": deviceID].compactMapValues { $0 }))
    }

    static func randomSecret() -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        return base64URL(Data(bytes))
    }

    static func base64URL(_ data: Data) -> String {
        data.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }
}
#endif
