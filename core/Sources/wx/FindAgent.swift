import Foundation
import WxCore

/// One of your agents: by its profile name, its name (any case) or an id.
func findAgent(_ s: Session, _ query: String) async throws -> Agent {
    let agents = try await s.engine.agents()
    let byProfile = try? Profile.load(query)
    guard let a = agents.first(where: { $0.id == byProfile?.userID || $0.name.lowercased() == query.lowercased() || matchesID($0.id, query) }) else {
        throw CLIError("No agent of yours matching \(query)")
    }
    return a
}
