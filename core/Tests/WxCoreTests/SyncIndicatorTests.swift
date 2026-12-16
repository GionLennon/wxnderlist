import Foundation
import Testing
@testable import WxCore

/// Juno: no sync indicator during the first sign-in. The indicator shows from the
/// first sync (a fresh session starts out syncing) and stays up 2 seconds at least.
struct SyncIndicatorTests {
    let start = Date(timeIntervalSince1970: 1_000_000)

    @Test func showsWhileSyncingAndAWhileAfter() {
        #expect(SyncIndicator.look(.syncing, lastStarted: nil, now: start) == .syncing)
        #expect(SyncIndicator.look(.syncing, lastStarted: start, now: start.addingTimeInterval(60)) == .syncing)
        // A quick sync: still up until 2 seconds from its start, then gone.
        #expect(SyncIndicator.look(.idle(start), lastStarted: start, now: start.addingTimeInterval(1.9)) == .syncing)
        #expect(SyncIndicator.look(.idle(start), lastStarted: start, now: start.addingTimeInterval(2)) == nil)
        #expect(SyncIndicator.look(.idle(start), lastStarted: nil, now: start) == nil)
    }

    @Test func offlineAndLimitedSayWhy() {
        #expect(SyncIndicator.look(.offline("No connection"), lastStarted: start, now: start) == .offline("No connection"))
        // Any other failure isn't Offline: the server could be reached.
        #expect(SyncIndicator.look(.failed("Couldn't sync"), lastStarted: start, now: start) == .couldntSync("Couldn't sync"))
        #expect(SyncIndicator.look(.limited("Too many at once"), lastStarted: nil, now: start) == .limited("Too many at once"))
        #expect(SyncIndicator.syncing.symbol == "arrow.triangle.2.circlepath")
        #expect(SyncIndicator.offline("").symbol == "icloud.slash")
        #expect(SyncIndicator.couldntSync("").symbol == "exclamationmark.arrow.triangle.2.circlepath")
    }
}
