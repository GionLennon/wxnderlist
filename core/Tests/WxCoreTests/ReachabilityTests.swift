import Foundation
import Testing
@testable import WxCore

/// What the sync loop does when the network changes: back online or another
/// way out, a fresh socket and a sync at once (not up to 30 seconds later).
struct ReachabilityTests {
    let wifi = NetworkState(online: true, interfaces: ["wifi"])
    let cell = NetworkState(online: true, interfaces: ["cellular"])
    let off = NetworkState(online: false)

    @Test func backOnlineReconnectsAtOnce() {
        #expect(NetworkState.reaction(from: off, to: wifi) == .reconnect)
    }

    @Test func anotherWayOutReconnects() {
        // Wi-Fi to cellular (walking out of the house): the old socket may be dead without knowing it.
        #expect(NetworkState.reaction(from: wifi, to: cell) == .reconnect)
        #expect(NetworkState.reaction(from: wifi, to: NetworkState(online: true, interfaces: ["wifi", "cellular"])) == .reconnect)
    }

    @Test func goingOfflineWaits() {
        #expect(NetworkState.reaction(from: wifi, to: off) == .offline)
        #expect(NetworkState.reaction(from: off, to: off) == .none)
    }

    @Test func theSameNetworkAgainIsNothing() {
        #expect(NetworkState.reaction(from: wifi, to: wifi) == .none)
    }

    @Test func theFirstStateIsNothing() {
        // The app just started: its first sync is on its way.
        #expect(NetworkState.reaction(from: nil, to: wifi) == .none)
        #expect(NetworkState.reaction(from: nil, to: off) == .none)
    }

    @Test func theCoordinatorAsksForASyncWhenTheNetworkComesBack() async throws {
        let engine = try SyncEngine(store: try Store(), transport: NoServer(), userID: "me")
        let transport = SocketTransport(baseURL: URL(string: "http://localhost:1")!, token: "t", userID: "me")
        let coordinator = SyncCoordinator(engine: engine, transport: transport, interval: .seconds(3600), debounce: .milliseconds(1), watchNetwork: false)
        await coordinator.networkChanged(wifi)
        await coordinator.networkChanged(off)
        // Offline: no sync asked for (it would only fail).
        #expect(await coordinator.wakeUp.nudged == false)
        await coordinator.networkChanged(wifi)
        // Back: a sync is asked for (the loop, waiting up to its interval, wakes at once).
        // (The nudge is handed to the wake-up on a task of its own: wait for it, up to 2 seconds.)
        var nudged = false
        for _ in 0..<200 where !nudged {
            nudged = await coordinator.wakeUp.nudged
            if !nudged { try await _Concurrency.Task.sleep(for: .milliseconds(10)) }
        }
        #expect(nudged)
    }
}
