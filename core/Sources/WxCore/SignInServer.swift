import Foundation

/// Which server the sign-in screen is for, and what it shows about that: one rule for the
/// iPhone and the Mac (fixtures/sign_in_server.json).
///
/// Normally it's our server, and the screen says nothing about servers but a quiet "Use another
/// server…". That shows one field, the address, and then signing in goes to that address and
/// never to ours. "Use Wxnderlist" takes the field away again.
public struct SignInServer: Equatable, Sendable {
    /// The server without the field: ours. A development build can pick staging or this Mac.
    public var home: ServerChoice
    public private(set) var showsField: Bool
    /// What's in the field, as typed. Kept when the field goes away and comes back.
    public private(set) var typed: String
    /// The other server signed in to last on this device, as its address.
    public let lastUsed: String?

    struct Answer: Equatable, Sendable {
        let server: String
        let options: SignInOptions
    }
    /// What answered at each address asked so far, by `key`.
    private var answers: [String: Answer] = [:]
    /// The last typed address that answered: the screen keeps its look while another is typed.
    private var held: String?

    /// `preset`: an address the build or a check starts on (WX_SERVER_URL).
    public init(preset: String? = nil, development: Bool = false, thisMac: Bool = true, lastUsed: String? = nil) {
        self.lastUsed = lastUsed
        let quick = ServerChoice.quick(development: development, thisMac: thisMac)
        home = quick.contains(.thisMac) ? .thisMac : .production
        showsField = false
        typed = ""
        // An unset build setting reads as "$(WX_SERVER_URL)".
        guard let preset = preset?.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "/")),
              !preset.isEmpty, !preset.hasPrefix("$(") else { return }
        if let choice = ServerChoice.named(preset), choice == .production || quick.contains(choice) {
            home = choice
        } else {
            (showsField, typed) = (true, preset)
        }
    }

    // ── What people do ──

    /// "Use another server…".
    public mutating func useAnother() { showsField = true }

    /// "Use Wxnderlist".
    public mutating func useOurs() { showsField = false }

    public mutating func type(_ text: String) {
        typed = text
        if text.isEmpty { held = nil }
    }

    // ── What shows ──

    /// Whether our Terms and Privacy Policy are what people agree to here: on our servers, also
    /// typed in the field. Whoever runs another server sets its rules.
    public var asksToAgree: Bool {
        !showsField || candidates.contains { [.production, .staging].contains(ServerChoice.named($0)) }
    }

    /// The quiet link: to the field, or back to our server.
    public var link: String { showsField ? SignInText.useOurs : SignInText.otherServer }

    /// The server used before, offered while the field is empty.
    public var offersLastUsed: String? { showsField && trimmed.isEmpty ? lastUsed : nil }

    /// The address shown has said what it offers (the screen won't change again for it).
    public var hasAnswered: Bool { answers[key] != nil }

    /// Which ways of signing in show.
    public func offer(builtInApple: Bool) -> SignInOffer {
        let answer = answers[key] ?? (showsField ? held.flatMap { answers[$0] } : nil)
        let addresses = candidates
        var offer = SignInOffer(answer?.options, server: answer?.server ?? addresses.first ?? "", builtInApple: builtInApple)
        // No address to sign in to yet: only the email, whose button says so.
        if addresses.isEmpty { (offer.apple, offer.tryIt) = (false, false) }
        return offer
    }

    // ── Where signing in goes ──

    public enum Address: Equatable, Sendable {
        case known(String)
        /// Typed without a scheme, or not asked yet: the first of these that answers.
        case find([String])
        /// Nothing to sign in to: what to say instead.
        case missing(String)
    }

    public var address: Address {
        if !showsField { return .known(home.url) }
        if let answer = answers[key] { return .known(answer.server) }
        if trimmed.isEmpty { return .missing(SignInText.serverMissing) }
        return candidates.isEmpty ? .missing(SignInText.notAServer) : .find(candidates)
    }

    /// The server a tap on Apple's own button is for (`AppleAsk`).
    public var appleServer: String {
        switch address {
        case .known(let server): server
        case .find(let addresses): addresses.first ?? ""
        case .missing: ""
        }
    }

    /// The addresses to ask what they offer, once typing stops; none when there's nothing new to
    /// ask, or it doesn't look like a whole address yet.
    public var toAsk: [String] {
        guard answers[key] == nil else { return [] }
        guard showsField else { return [home.url] }
        let whole = trimmed.contains("://") || trimmed.contains(".") || trimmed.contains(":") || key == "localhost"
        return whole ? candidates : []
    }

    /// Names what was asked, so a late answer is kept for the right address.
    public var key: String { showsField ? trimmed.lowercased() : home.url }

    public mutating func answered(_ server: String, _ options: SignInOptions, for key: String) {
        answers[key] = Answer(server: server, options: options)
        if showsField, key == self.key { held = key }
    }

    /// What to say when none of the addresses answered.
    public var nothingAnswered: String {
        let addresses = candidates
        let name = addresses.first.map(SignInLinkAccount.name(of:)) ?? trimmed
        let onlySecure = !trimmed.contains("://") && addresses.allSatisfy { $0.hasPrefix("https://") }
        return SignInText.nothingAnswered(at: name) + (onlySecure ? " " + SignInText.withoutHTTPS : "")
    }

    private var trimmed: String { typed.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var candidates: [String] { showsField ? Self.addresses(typed) : [home.url] }

    /// The addresses typed text can mean, in the order to try them; none when it isn't one. Without
    /// a scheme it's https, then http only on a private network: elsewhere, whoever is on the way
    /// could block https and read the rest, so http has to be typed. A page's path is left out.
    static func addresses(_ text: String) -> [String] {
        var text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        var schemes = ["https", "http"], given = false
        if let end = text.range(of: "://") {
            let scheme = text[..<end.lowerBound].lowercased()
            guard schemes.contains(scheme) else { return [] }
            (schemes, given) = ([scheme], true)
            text = String(text[end.upperBound...])
        }
        let host = String(text.prefix { !"/?#".contains($0) }).lowercased()
        let read = schemes.compactMap { scheme in ServerAddress("\(scheme)://\(host)") }
        return read.filter { given || $0.scheme == "https" || $0.isPrivate }.map(\.string)
    }
}

/// A server's address: http or https, and a plain host with perhaps a port. Lowercase, without
/// the scheme's own port.
struct ServerAddress {
    let scheme: String
    /// The host without its port.
    let host: String
    /// As it's shown: the host, and its port when there is one.
    let name: String
    var string: String { "\(scheme)://\(name)" }

    init?(_ text: String) {
        guard let match = text.lowercased().wholeMatch(of: /(https?):\/\/(\[[0-9a-f:.]+\]|[a-z0-9._\-]+)(?::([0-9]{1,5}))?\/?/) else { return nil }
        (scheme, host) = (String(match.1), String(match.2))
        var name = host
        if let given = match.3 {
            guard let port = Int(given), (1...65535).contains(port) else { return nil }
            if port != (scheme == "https" ? 443 : 80) { name += ":\(port)" }
        }
        self.name = name
        guard URL(string: "\(scheme)://\(name)")?.host() != nil else { return nil }
    }

    /// On this machine or a private network (Tailscale's addresses too).
    var isPrivate: Bool {
        if host.hasPrefix("[") { return host == "[::1]" || ["[fc", "[fd", "[fe8", "[fe9", "[fea", "[feb"].contains { host.hasPrefix($0) } }
        let parts = host.split(separator: ".", omittingEmptySubsequences: false)
        let numbers = parts.compactMap { UInt8($0) }
        if parts.count == 4, numbers.count == 4 {
            switch (numbers[0], numbers[1]) {
            case (10, _), (127, _), (192, 168), (169, 254), (172, 16...31), (100, 64...127): return true
            default: return false
            }
        }
        return parts.count == 1 || [".local", ".localhost", ".lan", ".home.arpa", ".internal"].contains { host.hasSuffix($0) }
    }
}

extension EmailAuth {
    /// The first of these addresses that answers, and what it offers.
    public static func find(_ addresses: [String]) async -> (server: String, options: SignInOptions)? {
        for address in addresses {
            if let url = URL(string: address), let options = await signInOptions(baseURL: url) { return (address, options) }
        }
        return nil
    }
}

/// The other server signed in to last, remembered on this device for the next sign-in.
public enum LastServer {
    static let key = "lastOtherServer"

    public static func saved(in defaults: UserDefaults) -> String? { defaults.string(forKey: key) }

    /// After signing in: ours isn't another server, and leaves the last one as it was.
    public static func save(_ server: String, in defaults: UserDefaults) {
        if !ServerChoice.isOurs(server) { defaults.set(server, forKey: key) }
    }

    public static func forget(in defaults: UserDefaults) { defaults.removeObject(forKey: key) }
}
