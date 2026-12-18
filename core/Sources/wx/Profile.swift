import Foundation
import WxCore

/// One simulated device: its own store, token and offline switch, under
/// `~/.wx/profiles/<name>/` (or `$WX_HOME/profiles/<name>/`).
struct Profile: Codable {
    var server: String
    var email: String
    var token: String
    var userID: String
    var offline: Bool = false
    /// An agent profile's secret MCP URL (Claude's Wxnderlist connector), kept to show it again.
    var mcpURL: String? = nil

    static var home: URL {
        if let custom = ProcessInfo.processInfo.environment["WX_HOME"] { return URL(fileURLWithPath: custom) }
        return FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".wx")
    }

    /// A name that's a folder of its own under `profiles/`: never that folder itself, or one outside it.
    static func check(_ name: String) throws {
        guard !name.isEmpty, !name.contains("/"), !name.hasPrefix("."), !name.hasPrefix("-") else {
            throw CLIError("\"\(name)\" can't be a profile's name: no slashes, and not starting with a dot or a dash.")
        }
    }

    static func directory(_ name: String) -> URL {
        home.appendingPathComponent("profiles").appendingPathComponent(name)
    }

    static func load(_ name: String) throws -> Profile {
        try check(name)
        let url = directory(name).appendingPathComponent("profile.json")
        guard let data = try? Data(contentsOf: url) else { throw CLIError(missing(name, existing: all())) }
        return try JSONDecoder().decode(Profile.self, from: data)
    }

    func save(_ name: String, in home: URL = home) throws {
        try Profile.check(name)
        let dir = home.appendingPathComponent("profiles").appendingPathComponent(name)
        // A store holds one account's lists: signed in as someone else (or on another server),
        // the old store goes, as `wx logout` would, and the next sync starts from nothing.
        if let data = try? Data(contentsOf: dir.appendingPathComponent("profile.json")),
           let old = try? JSONDecoder().decode(Profile.self, from: data), old.userID != userID || old.server != server {
            for suffix in ["", "-wal", "-shm"] { try? FileManager.default.removeItem(at: dir.appendingPathComponent("store.sqlite" + suffix)) }
        }
        // It holds the token and your lists: only for you.
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: dir.path)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let file = dir.appendingPathComponent("profile.json")
        try encoder.encode(self).write(to: file)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
    }

    /// An agent's address is made up by the server (`Wx.Agents.create_identity/3`).
    var isAgent: Bool { email.hasSuffix("@agents.wxnderlist.invalid") }

    static func storePath(_ name: String) -> String {
        directory(name).appendingPathComponent("store.sqlite").path
    }

    static func all(in home: URL = home) -> [String] {
        let dir = home.appendingPathComponent("profiles")
        return ((try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []).sorted()
            .filter { FileManager.default.fileExists(atPath: dir.appendingPathComponent($0).appendingPathComponent("profile.json").path) }
    }

    /// Renames a profile: its folder moves, and with it the sign-in and the store (nothing to sync
    /// again). Not onto one that's there, nor a name with a slash or starting with a dot.
    static func rename(_ old: String, to new: String, in home: URL = home) throws {
        let dir = home.appendingPathComponent("profiles")
        try check(new)
        let existing = all(in: home)
        guard existing.contains(old) else { throw CLIError(missing(old, existing: existing)) }
        let target = dir.appendingPathComponent(new)
        guard !FileManager.default.fileExists(atPath: target.path) else {
            throw CLIError("There's already a profile \"\(new)\". Pick another name, or `wx logout -p \(new)` first.")
        }
        try FileManager.default.moveItem(at: dir.appendingPathComponent(old), to: target)
    }

    /// No such profile: the ones there are (names only), and how to pick one or sign in.
    static func missing(_ name: String, existing: [String]) -> String {
        let signIn = "Sign in first: wx login -p \(name) --server default --email you@example.com (or --token <token>)."
        guard !existing.isEmpty else { return "No profile \"\(name)\", and none signed in yet. \(signIn)" }
        let others = existing.map { "\"\($0)\"" }.joined(separator: ", ")
        return "No profile \"\(name)\". Profiles here: \(others). Pick one with -p <name> (before or after the command), or set WX_PROFILE. Or: \(signIn)"
    }
}

/// A server's address as typed or saved, or why it can't be one.
func address(_ text: String) throws -> URL {
    guard let url = URL(string: text), ["http", "https"].contains(url.scheme?.lowercased() ?? ""), url.host != nil else {
        throw CLIError("\"\(text)\" isn't an address. Give it whole, like https://wx.example.com.")
    }
    return url
}

struct CLIError: Error, CustomStringConvertible {
    let description: String
    init(_ description: String) { self.description = description }
}
