import Foundation

/// `wx login --agent`: signs in as an agent once its owner allows it on a page in
/// their browser, on this computer or any other (the server's `Wx.AgentSignIn`,
/// docs/your-claude.md). The token is made here and the server only keeps its
/// hash, so nothing secret is in the link, on the page or in anything printed.
public enum AgentSignIn {
    public enum Answer: String, Sendable { case allowed, denied, expired, waiting }

    public struct Request: Sendable {
        public let token: String
        /// What the page shows too, so the person can check it's this request.
        public let code: String
        public let expires: Date
        public let server: URL

        /// The page for this request, and the one that asks for the code (easier to type).
        /// On the server `wx` was told to use: a reply never says what to open.
        public var url: URL { page.appendingPathComponent(code) }
        public var page: URL { server.appendingPathComponent("connect") }
    }

    /// 32 random bytes (the system's secure generator), as base64url.
    public static func newToken() -> String {
        var random = SystemRandomNumberGenerator()
        let bytes = (0..<32).map { _ in UInt8.random(in: .min ... .max, using: &random) }
        return Data(bytes).base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }

    public static func start(baseURL: URL, agent: String, device: String, now: Date = Date()) async throws -> Request {
        let token = newToken()
        let reply = try await EmailAuth.post(baseURL, "api/sign_in/agent", ["token": token, "agent": agent, "device": device])
        guard let code = reply["code"]?.stringValue, code.wholeMatch(of: /[A-Z]{4}-[A-Z]{4}/) != nil, let seconds = reply["expires_in"]?.intValue else {
            throw ApiError(status: 500, body: reply)
        }
        return Request(token: token, code: code, expires: now.addingTimeInterval(TimeInterval(seconds)), server: baseURL)
    }

    /// Waits for the person's answer. The server holds each question open and answers as they do;
    /// a dropped connection, or a server that's restarting, is asked again until the code runs out.
    public static func wait(for request: Request) async throws -> Answer {
        while Date() < request.expires {
            do {
                let reply = try await EmailAuth.post(request.server, "api/sign_in/agent/wait", ["token": request.token])
                if let answer = reply["status"]?.stringValue.flatMap(Answer.init), answer != .waiting { return answer }
            } catch {
                if let api = error as? ApiError, api.status < 500 { throw error }
                try await Task.sleep(for: .seconds(2))
            }
        }
        return .expired
    }

    /// Whether to open the page here: not with --no-browser, nor over SSH (it would open on the
    /// computer at the other end), nor on a Linux machine without a screen.
    public static func opensBrowser(noBrowser: Bool, environment: [String: String], linux: Bool) -> Bool {
        let has = { (key: String) in environment[key]?.isEmpty == false }
        if noBrowser || has("SSH_CONNECTION") || has("SSH_TTY") { return false }
        return !linux || has("DISPLAY") || has("WAYLAND_DISPLAY")
    }

    /// What `wx` says while it waits.
    public static func instructions(_ request: Request, opened: Bool) -> String {
        let minutes = max(1, Int((request.expires.timeIntervalSinceNow / 60).rounded()))
        return """
            \(opened ? "Opening this page in your browser. Allow the sign-in there" : "To allow this sign-in, open this page on any device"):

              \(request.url.absoluteString)

            Check that it shows this code: \(request.code)
            \(opened ? "" : "(Or go to \(request.page.absoluteString) and type the code.)\n")
            Waiting for you to allow it (\(minutes) minutes)...
            """
    }
}
