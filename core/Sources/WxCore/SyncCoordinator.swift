import Foundation
import GRDB

/// Calls back after every committed change to the store: local edits, live
/// updates and walks alike. Apps reload their views from it. The callback runs
/// on a background queue; hop to the main thread yourself.
public final class StoreObserver: @unchecked Sendable {
    let cancellable: AnyDatabaseCancellable

    init(_ cancellable: AnyDatabaseCancellable) { self.cancellable = cancellable }

    public func cancel() { cancellable.cancel() }
}

extension Store {
    public func observe(_ onChange: @escaping @Sendable () -> Void) throws -> StoreObserver {
        let observation = DatabaseRegionObservation(tracking: .fullDatabase)
        let cancellable = try observation.start(in: db, onError: { _ in }, onChange: { _ in onChange() })
        return StoreObserver(cancellable)
    }
}

/// Keeps an app in sync without it thinking about when: a sync on start, one
/// shortly after local edits (`nudge()`), one shortly after a live update
/// arrives (to dry the wet paint), one as soon as the network comes back or
/// changes (a fresh socket: the old one may be dead without knowing it), one
/// as soon as the socket drops (it connects again: a few seconds' random wait
/// first, so a deploy doesn't bring every app back at once), again and again
/// after a failed sync (1, 2, 4… up to 60 seconds apart), and one every
/// `interval`, 10 minutes, only a safety net: changes arrive pushed over the
/// socket, and nothing polls. Syncs never overlap; nudges during a sync
/// coalesce into one more.
///
/// In the background (iOS, `enterBackground()`), no syncs on the interval:
/// the app syncs once on its way out and when iOS wakes it for a background
/// refresh (`syncInBackground()`, which closes the socket after), and back in
/// front (`enterForeground()`) it gets a fresh socket and a sync at once.
public actor SyncCoordinator {
    public enum Status: Sendable, Equatable {
        case idle(Date)
        case syncing
        /// A sync failed while the server could be reached (it answered, or refused the
        /// socket): plain words, never the error itself (UserFacingError.syncStatus).
        case failed(String)
        /// This device can't reach the server (no network, a timeout, refused): plain words.
        case offline(String)
        /// The server's rate limits: too many at once. Its plain message; nothing
        /// is dropped, and the next sync sends the rest.
        case limited(String)
    }

    public nonisolated let engine: SyncEngine
    public nonisolated let transport: SocketTransport
    let interval: Duration
    let debounce: Duration
    var loop: _Concurrency.Task<Void, Never>?
    let wakeUp = WakeUp()
    var statusHandler: (@Sendable (Status) -> Void)?
    var failureHandler: (@Sendable (Error) -> Void)?
    /// The real network's changes (nil in tests, where this Mac's own network changing,
    /// Wi-Fi or a VPN, opened a fresh socket mid-test: networkChanged is called by hand there).
    let network: NetworkWatcher?
    var networkState: NetworkState?

    /// The longest random wait before connecting again after a drop.
    let reconnectJitter: Duration
    /// The first wait after a failed sync (doubled each time, up to 60 seconds).
    let retry: Duration

    public init(engine: SyncEngine, transport: SocketTransport, interval: Duration = .seconds(600), debounce: Duration = .milliseconds(400), watchNetwork: Bool = true,
                reconnectJitter: Duration = .seconds(10), retry: Duration = .seconds(1)) {
        self.reconnectJitter = reconnectJitter
        self.retry = retry
        self.network = watchNetwork ? NetworkWatcher() : nil
        self.engine = engine
        self.transport = transport
        self.interval = interval
        self.debounce = debounce
    }

    public func onStatus(_ handler: (@Sendable (Status) -> Void)?) { statusHandler = handler }

    /// Each failed sync's error itself, for tools that count what went wrong (converge load).
    /// People see the status's plain words instead.
    public func onFailure(_ handler: (@Sendable (Error) -> Void)?) { failureHandler = handler }

    public func start() async {
        guard loop == nil else { return }
        await engine.setLiveChangeHandler { [weak self] in _Concurrency.Task { await self?.nudge() } }
        network?.start { [weak self] state in _Concurrency.Task { await self?.networkChanged(state) } }
        await transport.onDrop { [weak self] in _Concurrency.Task { await self?.socketDropped() } }
        let interval = interval, debounce = debounce, wakeUp = wakeUp, retry = retry
        loop = _Concurrency.Task { [weak self] in
            guard let self else { return }
            var failures = 0
            func count(_ attempt: Attempt) {
                if case .ran(let error) = attempt { failures = error == nil ? 0 : failures + 1 }
            }
            // Listening first: a change sent during the first sync waits for it (the engine queues
            // live updates while it holds the network) instead of being missed until the next one.
            await self.engine.startLiveUpdates(from: self.transport)
            count(await self.syncOnce())
            while !_Concurrency.Task.isCancelled {
                // Wait for a nudge or the interval (after a failure, the retry), whichever comes first.
                let wait = failures == 0 ? interval : SyncCoordinator.backoff(retry, failures: failures)
                let nudged = await wakeUp.wait(upTo: wait)
                // In the background only asked-for syncs run (the interval is for a socket in front).
                if !nudged, await self.inBackground { continue }
                try? await _Concurrency.Task.sleep(for: debounce)
                // A nudge after local edits only pushes (the changes come back over the socket with
                // their revisions); the interval, a retry, nudges that asked for one, and anything in
                // the background (no socket there, so nothing comes back) walk.
                let walk = await self.takeWalkWanted(), background = await self.inBackground
                count(await self.syncOnce(walk: walk || !nudged || background))
            }
        }
    }

    public func stop() async {
        loop?.cancel()
        loop = nil
        network?.stop()
        await wakeUp.stop()
        await engine.stopLiveUpdates()
        await transport.disconnect()
    }

    /// The network changed: back online or on another way out, a fresh socket and a sync now.
    func networkChanged(_ state: NetworkState) async {
        let reaction = NetworkState.reaction(from: networkState, to: state)
        networkState = state
        guard reaction == .reconnect else { return }
        await transport.disconnect()
        nudgeToWalk()
    }

    /// The next sync walks: a fresh socket may have missed live updates while there was none.
    var walkWanted = false

    func takeWalkWanted() -> Bool {
        defer { walkWanted = false }
        return walkWanted
    }

    /// A sync soon that walks (a new socket, back in front, a failure before).
    func nudgeToWalk() {
        walkWanted = true
        nudge()
    }

    /// After `failures` failed syncs in a row: `retry`, doubled each time, at most 60 seconds.
    static func backoff(_ retry: Duration, failures: Int) -> Duration {
        min(retry * (1 << min(max(failures - 1, 0), 10)), .seconds(60))
    }

    /// The socket dropped by itself: connect again (with the sync that does it) after
    /// a random wait, unless in the background (iOS closes it there on purpose).
    func socketDropped() async {
        guard !inBackground else { return }
        let most = reconnectJitter.components.seconds * 1000 + reconnectJitter.components.attoseconds / 1_000_000_000_000_000
        if most > 0 { try? await _Concurrency.Task.sleep(for: .milliseconds(Int64.random(in: 0...most))) }
        guard !inBackground else { return }
        nudgeToWalk()
    }

    /// Ask for a sync soon (after local edits: it pushes, and walks only if one is owed).
    public func nudge() { let wakeUp = wakeUp; _Concurrency.Task { await wakeUp.nudge() } }

    /// Sync now and wait for it. A sync already under way (the one at launch)
    /// may have started before what the caller wants to see: wait for it to
    /// end, then run one more. `syncAndWait` is this, throwing what a failed sync threw.
    public func syncNow() async { try? await syncAndWait() }

    var syncing = false
    /// Callers of `syncNow` waiting for the sync under way to end.
    var idleWaiters: [CheckedContinuation<Void, Never>] = []

    enum Attempt {
        /// Another sync was under way (a nudge asks for one more after it).
        case busy
        /// It ran; the error if it failed (too many at once, 429, isn't a failure: the walk ran).
        case ran(Error?)
    }

    /// When a sync last finished, and what the last failed one ran into (DiagnosticLog.describe's
    /// words), for the diagnostic report.
    var lastSynced: Date?
    var lastError: String?
    public func diagnostics() -> (lastSynced: Date?, lastError: String?) { (lastSynced, lastError) }

    @discardableResult
    func syncOnce(walk: Bool = true) async -> Attempt {
        guard !syncing else {
            if walk { walkWanted = true }
            nudge()
            return .busy
        }
        syncing = true
        defer {
            syncing = false
            let waiting = idleWaiters
            idleWaiters = []
            for continuation in waiting { continuation.resume() }
        }
        statusHandler?(.syncing)
        do {
            try await engine.sync(walk: walk)
            lastSynced = Date()
            statusHandler?(.idle(lastSynced!))
            return .ran(nil)
        } catch let error as ApiError where error.isRateLimited {
            lastError = "too many at once (429)"
            DiagnosticLog.shared.record("sync", lastError!)
            statusHandler?(.limited(error.message ?? String(localized: "Too many changes at once. They'll be sent in a few minutes.")))
            return .ran(nil)
        } catch {
            lastError = DiagnosticLog.describe(error)
            DiagnosticLog.shared.record("sync", lastError!)
            failureHandler?(error)
            statusHandler?(UserFacingError.syncStatus(for: error))
            await transport.disconnect()  // reconnect fresh next time
            walkWanted = true  // and walk then: the new socket missed what came meanwhile
            return .ran(error)
        }
    }

    /// Syncs and waits for that sync, even when one is under way: it waits for
    /// that one to end, then syncs again (what changed meanwhile comes too).
    /// Throws what a failed sync threw.
    public func syncAndWait() async throws {
        while true {
            while syncing { await withCheckedContinuation { idleWaiters.append($0) } }
            if case .ran(let error) = await syncOnce() {
                if let error { throw error }
                return
            }
        }
    }

    // MARK: In the background (iOS)

    /// The app is in the background: no syncs on the interval.
    public private(set) var inBackground = false

    /// The app went to the background (or iOS launched it there).
    public func enterBackground() { inBackground = true }

    /// One sync while in the background (going there, or a background refresh):
    /// connects if needed, syncs, then closes the socket, since iOS suspends
    /// the app soon after and a suspended socket only dies without saying so.
    /// Throws what a failed sync threw.
    public func syncInBackground() async throws {
        inBackground = true
        var failure: Error?
        do { try await syncAndWait() } catch { failure = error }
        // Back in front meanwhile: keep the socket (its live updates are wanted now).
        if inBackground { await transport.disconnect() }
        if let failure { throw failure }
    }

    /// The app is in front again: a fresh socket (the old one may have died
    /// while the app was suspended) and a sync at once. Nothing if it wasn't
    /// in the background.
    public func enterForeground() async {
        guard inBackground else { return }
        inBackground = false
        // A sync under way has its own socket (the background one); the nudge syncs again after it.
        if !syncing { await transport.disconnect() }
        nudgeToWalk()
    }
}

/// What the sync loop waits on between syncs: a nudge, or the interval running
/// out, whichever comes first. Nudges while nobody waits are kept (one is
/// enough) for the next wait.
///
/// It's a continuation, not an AsyncStream: cancelling a task that waits on an
/// AsyncStream finishes the stream for good, so every later wait would return at
/// once and the app would sync without stopping.
actor WakeUp {
    var nudged = false
    var waiter: CheckedContinuation<Bool, Never>?
    var round = 0
    var stopped = false

    func nudge() {
        if let waiter {
            self.waiter = nil
            waiter.resume(returning: true)
        } else {
            nudged = true
        }
    }

    /// True when a nudge (or `stop`) ended the wait, false when the interval ran out.
    @discardableResult
    func wait(upTo interval: Duration) async -> Bool {
        if nudged || stopped {
            nudged = false
            return true
        }
        round += 1
        let round = round
        return await withCheckedContinuation { continuation in
            waiter = continuation
            _Concurrency.Task {
                try? await _Concurrency.Task.sleep(for: interval)
                self.timeUp(round)
            }
        }
    }

    func timeUp(_ round: Int) {
        guard round == self.round, let waiter else { return }
        self.waiter = nil
        waiter.resume(returning: false)
    }

    func stop() {
        stopped = true
        nudge()
    }
}

