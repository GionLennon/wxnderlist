import Foundation

/// Which server `wx login` signs in to, and what it says when that fails.
///
/// A token or an email says nothing about its server, so nothing is assumed:
/// `--server`, else `$WX_SERVER_URL`, else the development server on this Mac
/// only with `--dev`. Without any of them login stops and says to give one,
/// rather than quietly trying localhost (where a token from production gets
/// "the server had a problem" from a broken dev server). Every failure names
/// the server it tried.
public enum LoginServer {
    public static let developmentURL = ServerChoice.thisMacURL
    /// `--server default`: the server the apps start on.
    public static let defaultWord = "default"

    public enum Problem: Error, Equatable, CustomStringConvertible {
        case none
        case notAnAddress(String)

        public var description: String {
            switch self {
            case .none:
                "Which server? Give --server default for ours (\(ServerChoice.productionURL)), --server <address> for another, or --dev for the development server on this Mac (\(LoginServer.developmentURL))."
            case .notAnAddress(let text):
                "\"\(text)\" isn't a server address: give one like https://wx.example.com, or \"default\" for ours."
            }
        }
    }

    /// The server to sign in to: `server` (--server), else `environment`
    /// ($WX_SERVER_URL), else the development server with `dev`.
    public static func resolve(server: String?, environment: String?, dev: Bool) throws(Problem) -> URL {
        let given = [server, environment].lazy.compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }.first { !$0.isEmpty }
        guard let given = given ?? (dev ? developmentURL : nil) else { throw .none }
        let text = given.lowercased() == defaultWord ? ServerChoice.productionURL : given
        let trimmed = text.hasSuffix("/") ? String(text.dropLast()) : text
        guard let url = URL(string: trimmed), ["http", "https"].contains(url.scheme ?? ""), url.host() != nil else { throw .notAnAddress(text) }
        return url
    }

    /// What went wrong, naming the server: "Couldn't reach http://localhost:4000 …",
    /// "http://localhost:4000 had a problem (500) …", "That token doesn't work on …".
    public static func describe(_ error: Error, server: String, withToken: Bool = false) -> String {
        if let api = error as? ApiError {
            switch api.status {
            case 500...:
                return "\(server) had a problem (\(api.status)). Is that the right server? Give the one the token or account is on with --server."
            case 401 where withToken:
                return "That token doesn't work on \(server). Is it from this server? Give the right one with --server."
            case 404:
                return "\(server) doesn't look like a Wxnderlist server (404). Check the address given with --server."
            default:
                return "\(server) refused (\(api.status)): \(api.message ?? api.code ?? "\(api.body)")"
            }
        }
        if let url = error as? URLError {
            return "Couldn't reach \(server): \(url.localizedDescription) Check the address given with --server."
        }
        return "Signing in to \(server) failed: \(error.localizedDescription)"
    }
}
