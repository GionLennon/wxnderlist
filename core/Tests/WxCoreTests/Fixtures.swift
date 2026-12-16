import Foundation

/// Loads JSON files from the repository's shared `fixtures/` folder.
enum Fixtures {
    static var directory: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent() // WxCoreTests
            .deletingLastPathComponent() // Tests
            .deletingLastPathComponent() // core
            .deletingLastPathComponent() // repo root
            .appendingPathComponent("fixtures")
    }

    static func load<T: Decodable>(_ name: String, as type: T.Type) throws -> T {
        let data = try Data(contentsOf: directory.appendingPathComponent(name))
        return try JSONDecoder().decode(T.self, from: data)
    }
}
