import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// What a server says about signing in to it (GET /api/sign_in/options). Nil: it doesn't say
/// (an older server).
public struct SignInOptions: Equatable, Sendable, Decodable {
    public var apple: Bool?
    public var appleWeb: Bool?
    public var emailCodes: Bool?
    public var newAccounts: Bool?
    public var tryIt: Bool?

    enum CodingKeys: String, CodingKey {
        case apple, appleWeb = "apple_web", emailCodes = "email_codes", newAccounts = "new_accounts", tryIt = "try_without_account"
    }

    public init(apple: Bool? = nil, appleWeb: Bool? = nil, emailCodes: Bool? = nil, newAccounts: Bool? = nil, tryIt: Bool? = nil) {
        (self.apple, self.appleWeb, self.emailCodes, self.newAccounts, self.tryIt) = (apple, appleWeb, emailCodes, newAccounts, tryIt)
    }
}

/// What the sign-in screen (and linking an Apple ID in Settings) shows for a server:
/// fixtures/sign_in_offer.json.
///
/// While the answer is unknown, our own servers show what they've always had; another server
/// shows no Apple button until it says (and never Apple's own sign-in). So the screen changes at most once per server.
public struct SignInOffer: Equatable, Sendable {
    public var apple: Bool
    /// Asking for a code emails one. Without it, a code comes from a device that's signed in.
    public var emailCodes: Bool
    /// A new email gets an account. Without it, whoever runs the server adds people.
    public var newAccounts: Bool
    public var tryIt: Bool

    /// `options`: nil while unknown. `builtInApple`: this copy of the app can use Apple's own sign-in
    /// (the iPhone app, the Mac app from the App Store); the Mac download needs `appleWeb`.
    public init(_ options: SignInOptions?, server: String, builtInApple: Bool) {
        if let options {
            // Apple's own sign-in gives a token for our apps, which other servers don't take. It's tied
            // to the server it was asked for (`AppleAsk`). Its web sign-in is the server's own.
            apple = (options.apple ?? true) && (builtInApple ? ServerChoice.isOurs(server) : options.appleWeb == true)
        } else {
            apple = builtInApple && ServerChoice.isOurs(server)
        }
        emailCodes = options?.emailCodes ?? true
        newAccounts = options?.newAccounts ?? true
        tryIt = options?.tryIt ?? false
    }
}

extension ServerChoice {
    /// One of the project's own servers, under any of its names.
    public static func isOurs(_ server: String) -> Bool {
        let address = server.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        return [productionURL, stagingURL].contains(address) || formerURLs[address] != nil
    }
}

extension EmailAuth {
    /// What this server offers; nil when it couldn't be asked. A server that has no such
    /// request is an older one: it doesn't say.
    public static func signInOptions(baseURL: URL) async -> SignInOptions? {
        guard let (data, response) = try? await URLSession.shared.data(for: URLRequest(url: baseURL.appendingPathComponent("api/sign_in/options"), timeoutInterval: 8)),
              let status = (response as? HTTPURLResponse)?.statusCode, status < 500 else { return nil }
        return (status == 200 ? try? JSONDecoder().decode(SignInOptions.self, from: data) : nil) ?? SignInOptions()
    }
}
