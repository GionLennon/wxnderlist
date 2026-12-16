#if canImport(CryptoKit)
import CryptoKit
import Foundation
import Security

extension EmailAuth {
    /// Apple's web sign-in, for apps that can't use the built-in kind (the Mac download).
    /// `start` is the page to open in a sign-in sheet; it ends at `wxnderlist://apple-sign-in?code=…`
    /// (or `?error=…`). `verifier` is the secret that makes the code work: keep it until `finishAppleWebSignIn`.
    public static func startAppleWeb(baseURL: URL, device: String) -> (start: URL, verifier: String) {
        var bytes = [UInt8](repeating: 0, count: 32)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        let verifier = base64URL(Data(bytes))
        let challenge = base64URL(Data(SHA256.hash(data: Data(verifier.utf8))))
        var components = URLComponents(url: baseURL.appendingPathComponent("auth/apple"), resolvingAgainstBaseURL: false)!
        components.queryItems = [URLQueryItem(name: "challenge", value: challenge), URLQueryItem(name: "device", value: device)]
        return (components.url!, verifier)
    }

    /// The code from the sign-in sheet, and the verifier from `startAppleWeb`, for a device token; and
    /// whether it's a new account to ask a name for (`SignedIn.newAccount`).
    public static func finishAppleWebSignIn(baseURL: URL, code: String, verifier: String) async throws -> SignedIn {
        try SignedIn(reply: try await post(baseURL, "api/sign_in/apple/web", ["code": code, "verifier": verifier]))
    }

    static func base64URL(_ data: Data) -> String {
        data.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }
}
#endif
