import ArgumentParser
import Foundation
import WxCore

struct Picture: AsyncParsableCommand {
    static let configuration = CommandConfiguration(abstract: "Set your profile picture (a PNG or JPEG), or remove it with --remove. Co-members see it.")
    @OptionGroup var common: Common
    @Argument var path: String?
    @Flag(help: "Remove your picture; your initials show instead.") var remove = false

    func validate() throws {
        if remove == (path != nil) { throw ValidationError("Give a picture's path, or --remove.") }
    }

    func run() async throws {
        guard let path else {
            return try await withSession(common) { s in
                try await s.sync(common)
                try await s.engine.removeAvatar()
                try await s.sync(common)
                print("Picture removed.")
            }
        }
        let full = URL(fileURLWithPath: path).standardizedFileURL.path
        guard FileManager.default.fileExists(atPath: full) else { throw CLIError("No file at \(path)") }
        let type = full.lowercased().hasSuffix(".png") ? "image/png" : "image/jpeg"
        try await withSession(common) { s in
            try await s.sync(common)
            try await s.engine.setAvatar(imageAt: full, contentType: type)
            try await s.sync(common)
            print("Picture set.")
        }
    }
}
