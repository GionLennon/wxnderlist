import Foundation
import Testing
@testable import wx

/// `wx profiles rename`: the folder moves with its sign-in and store; never onto another.
@Suite struct ProfileRenameTests {
    func home(with profiles: [String]) throws -> URL {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent("wx-rename-\(UUID().uuidString)")
        for name in profiles {
            let dir = home.appendingPathComponent("profiles").appendingPathComponent(name)
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try Data("{}".utf8).write(to: dir.appendingPathComponent("profile.json"))
            try Data(name.utf8).write(to: dir.appendingPathComponent("store.sqlite"))
        }
        return home
    }

    @Test func aProfileRenamedKeepsItsStore() throws {
        let home = try home(with: ["claude", "yarrow"])
        defer { try? FileManager.default.removeItem(at: home) }
        try Profile.rename("claude", to: "wxnderlist", in: home)
        #expect(Profile.all(in: home) == ["wxnderlist", "yarrow"])
        let store = home.appendingPathComponent("profiles/wxnderlist/store.sqlite")
        #expect(try String(contentsOf: store, encoding: .utf8) == "claude")
    }

    @Test func notOntoAnotherNorFromNothingNorABadName() throws {
        let home = try home(with: ["claude", "yarrow"])
        defer { try? FileManager.default.removeItem(at: home) }
        #expect(throws: CLIError.self) { try Profile.rename("claude", to: "yarrow", in: home) }
        #expect(throws: CLIError.self) { try Profile.rename("nobody", to: "someone", in: home) }
        for bad in ["", "a/b", ".hidden", "-p"] {
            #expect(throws: CLIError.self) { try Profile.rename("claude", to: bad, in: home) }
        }
        #expect(Profile.all(in: home) == ["claude", "yarrow"])
        #expect(try String(contentsOf: home.appendingPathComponent("profiles/yarrow/store.sqlite"), encoding: .utf8) == "yarrow")
    }

    @Test func signingInAsSomeoneElseForgetsTheOldStore() throws {
        let home = try home(with: [])
        defer { try? FileManager.default.removeItem(at: home) }
        let store = home.appendingPathComponent("profiles/cy/store.sqlite")
        try Profile(server: "http://localhost:1", email: "cy@example.com", token: "t1", userID: "u1").save("cy", in: home)
        try Data("cy's lists".utf8).write(to: store)
        // The same account again (a new token): the store stays.
        try Profile(server: "http://localhost:1", email: "cy@example.com", token: "t2", userID: "u1").save("cy", in: home)
        #expect(FileManager.default.fileExists(atPath: store.path))
        // Another account on the same profile: its lists aren't theirs.
        try Profile(server: "http://localhost:1", email: "dee@example.com", token: "t3", userID: "u2").save("cy", in: home)
        #expect(!FileManager.default.fileExists(atPath: store.path))
        // The same account on another server: so is the store.
        try Data("dee's lists".utf8).write(to: store)
        try Profile(server: "http://localhost:2", email: "dee@example.com", token: "t4", userID: "u2").save("cy", in: home)
        #expect(!FileManager.default.fileExists(atPath: store.path))
    }

    @Test func profilesStillListsByDefault() throws {
        let command = try WX.parseAsRoot(["profiles"])
        #expect(command is Profiles.ListProfiles)
        #expect(try WX.parseAsRoot(["profiles", "rename", "claude", "wxnderlist"]) is Profiles.RenameProfile)
    }
}
