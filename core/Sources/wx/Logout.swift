import ArgumentParser
import Foundation
import WxCore

struct Logout: AsyncParsableCommand {
    static let configuration = CommandConfiguration(abstract: "Sign this profile out: revokes its token and forgets its local data.")
    @OptionGroup var common: Common
    @Flag(help: "Sign out even if changes here haven't been sent yet (they're lost).") var yes = false

    func run() async throws {
        let profile = try Profile.load(common.profile)
        let store = Profile.storePath(common.profile)
        if !yes, FileManager.default.fileExists(atPath: store), try Store(path: store).hasPending() {
            throw CLIError("Some changes on this profile haven't been sent yet. Send them with `wx sync -p \(common.profile)`, or sign out and lose them with --yes.")
        }
        var revoked = true
        do { try await EmailAuth.signOut(baseURL: try address(profile.server), token: profile.token) } catch { revoked = false }
        try FileManager.default.removeItem(at: Profile.directory(common.profile))
        print("Signed out of \(profile.email) on profile \"\(common.profile)\".")
        if !revoked {
            print("The server couldn't be told, so this sign-in still works there. Remove it in Settings ▸ Devices & Security.")
        }
    }
}
