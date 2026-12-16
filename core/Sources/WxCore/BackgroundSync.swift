import Foundation

/// Background refresh on iOS: now and then the system wakes the app for a
/// short while (a `BGAppRefreshTask`), and it runs its usual sync over the
/// socket, so what it shows is already current when it's opened. The app
/// also syncs once on its way to the background. iOS decides when (and
/// whether) a refresh runs; this only asks.
public enum BackgroundRefresh {
    /// How long after one refresh (or going to the background) the next may begin, at the earliest.
    public static let interval: TimeInterval = 15 * 60

    /// How long one background sync may take. iOS gives an app refresh about
    /// 30 seconds (and a little to finish on the way to the background); stop
    /// well before, so the app reports in time.
    public static let deadline: Duration = .seconds(20)

    /// The task's identifier: the app's bundle ID and ".refresh". Info.plist's
    /// BGTaskSchedulerPermittedIdentifiers lists the same, built from
    /// $(PRODUCT_BUNDLE_IDENTIFIER), so a build under other IDs works too.
    public static func identifier(bundleID: String) -> String { bundleID + ".refresh" }

    /// When to ask for the next refresh, scheduled at `now`.
    public static func earliestBegin(after now: Date) -> Date { now.addingTimeInterval(interval) }

    /// What `setTaskCompleted(success:)` gets: only a sync that finished is a success.
    public static func succeeded(_ outcome: BackgroundSyncRun.Outcome) -> Bool { outcome == .synced }
}

/// One background sync on iOS's clock. `run()` starts `work` (the app's own
/// sync) and returns how it went. Time runs out at `deadline`, or when iOS
/// says so (`expire()`, from the task's expirationHandler): then `stop` closes
/// the socket, so requests in flight fail at once, the work is cancelled, and
/// the run reports `.expired` once the work has stopped (or after `grace`, if
/// it doesn't). Nothing is left half-written: each step of the sync is its own
/// transaction, and a parent's revision is saved only after everything under
/// it (docs/architecture.md), so the next sync carries on where this one stopped.
/// The outcome is reported once; later calls to `run()` get the same.
public actor BackgroundSyncRun {
    public enum Outcome: Sendable, Equatable {
        case synced
        case failed(String)
        case expired
    }

    let deadline: Duration
    let grace: Duration
    let work: @Sendable () async throws -> Void
    let stop: @Sendable () async -> Void
    public private(set) var outcome: Outcome?
    var expired = false
    var started = false
    var worker: _Concurrency.Task<Void, Never>?
    var timer: _Concurrency.Task<Void, Never>?
    var waiters: [CheckedContinuation<Outcome, Never>] = []

    public init(deadline: Duration = BackgroundRefresh.deadline, grace: Duration = .seconds(1),
                work: @escaping @Sendable () async throws -> Void, stop: @escaping @Sendable () async -> Void) {
        self.deadline = deadline
        self.grace = grace
        self.work = work
        self.stop = stop
    }

    /// Runs the work (once) and waits for the outcome.
    public func run() async -> Outcome {
        if let outcome { return outcome }
        if !started {
            started = true
            // Time ran out before it began: don't start.
            if expired {
                finish(.expired)
                return .expired
            }
            let work = work, deadline = deadline
            worker = _Concurrency.Task {
                let result: Outcome
                do {
                    try await work()
                    result = .synced
                } catch {
                    result = .failed(String(describing: error))
                }
                await self.workEnded(result)
            }
            timer = _Concurrency.Task {
                try? await _Concurrency.Task.sleep(for: deadline)
                if !_Concurrency.Task.isCancelled { await self.expire() }
            }
        }
        return await withCheckedContinuation { waiters.append($0) }
    }

    /// Time's up: stop the work and report `.expired`.
    public func expire() async {
        guard outcome == nil, !expired else { return }
        expired = true
        guard started else { return }
        worker?.cancel()
        let grace = grace
        _Concurrency.Task {
            try? await _Concurrency.Task.sleep(for: grace)
            await self.finish(.expired)
        }
        await stop()
    }

    func workEnded(_ result: Outcome) {
        finish(expired ? .expired : result)
    }

    func finish(_ result: Outcome) {
        guard outcome == nil else { return }
        outcome = result
        timer?.cancel()
        let waiting = waiters
        waiters = []
        for continuation in waiting { continuation.resume(returning: result) }
    }
}
