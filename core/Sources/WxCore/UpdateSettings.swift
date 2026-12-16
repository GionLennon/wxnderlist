import Foundation

/// Whether a Mac build updates itself (docs/mac-updates.md): only with a feed and
/// the public key updates are signed with. Development builds have neither.
public struct UpdateSettings: Equatable, Sendable {
    public let feed: URL
    public let publicKey: Data

    public init?(feed: String?, publicKey: String?) {
        guard let feed, let url = URL(string: feed), let host = url.host(), !host.isEmpty,
              // Plain http only from this Mac, for bin/update-check.
              url.scheme == "https" || (url.scheme == "http" && (host == "localhost" || host == "127.0.0.1")),
              let publicKey, let key = Data(base64Encoded: publicKey), key.count == 32
        else { return nil }
        self.feed = url
        self.publicKey = key
    }

    public init?(info: [String: Any]) {
        self.init(feed: info["SUFeedURL"] as? String, publicKey: info["SUPublicEDKey"] as? String)
    }
}
