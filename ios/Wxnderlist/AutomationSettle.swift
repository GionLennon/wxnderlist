import Foundation
import notify
import WxCore

/// What launch-time automation waits for between steps: never a guessed pause.
/// A step goes on once what it started has run (the main queue's work) and sync
/// is idle with nothing left to send, checked again on each change (Observation
/// on the session's sync status and store version), the moment it's true.
@MainActor enum Settle {
    /// The main queue's work queued so far has run (twice: work it queues in turn).
    static func drain() async {
        for _ in 0..<2 { await withCheckedContinuation { c in DispatchQueue.main.async { c.resume() } } }
    }

    /// Not syncing, and nothing left to send, or sync failed (Offline, the account gone):
    /// nothing more happens until a retry, so there's nothing to wait for.
    static func settled(_ session: Session) -> Bool {
        switch session.status {
        case .syncing: return false
        case .failed, .offline, .limited: return true
        case .idle: return !((try? session.store.hasPending()) ?? true)
        }
    }

    /// Until settled (at most `limit`); false if it never was.
    @discardableResult
    static func step(_ session: Session, atMost limit: TimeInterval = 10) async -> Bool {
        await drain()
        let end = Date().addingTimeInterval(limit)
        while !settled(session) {
            if Date() >= end { return false }
            await change(session, within: end.timeIntervalSinceNow)
        }
        await drain()
        return true
    }

    /// Settled and then nothing changed for `quiet` (what arrives in more than one
    /// sync, say), at most `limit`: what `wait:N` waits for.
    static func calm(_ session: Session, atMost limit: TimeInterval, quiet: TimeInterval = 0.3) async {
        let end = Date().addingTimeInterval(limit)
        while Date() < end {
            guard await step(session, atMost: end.timeIntervalSinceNow) else { return }
            if !(await change(session, within: min(quiet, end.timeIntervalSinceNow))) { return }
        }
    }

    /// Until the session's sync status, store version or who's here changes (true), or `seconds` pass (false).
    @discardableResult
    static func change(_ session: Session, within seconds: TimeInterval) async -> Bool {
        let once = Once()
        return await withCheckedContinuation { c in
            once.continuation = c
            withObservationTracking {
                _ = session.status
                _ = session.version
                _ = session.changeCount
                _ = session.present
            } onChange: {
                DispatchQueue.main.async { once.resume(true) }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + max(0, seconds)) { once.resume(false) }
        }
    }

    final class Once {
        var continuation: CheckedContinuation<Bool, Never>?
        func resume(_ value: Bool) {
            continuation?.resume(returning: value)
            continuation = nil
        }
    }
}

/// The check script tells the app something happened (it's done changing things
/// as another device) with a Darwin notification: `simctl spawn <sim> notifyutil
/// -p app.wx.automation.<event>`. The app tells the script with a file in
/// Documents, which the script watches (kqueue) instead of looking again and again.
@MainActor enum ScriptSignal {
    static func name(_ event: String) -> String { "app.wx.automation.\(event)" }

    /// Registers for `event`, runs `first` (which tells the script to go), then
    /// waits for the script's notification: no race, it can't come before we listen.
    /// False if it didn't come within `seconds`.
    static func wait(for event: String, atMost seconds: TimeInterval, after first: () -> Void) async -> Bool {
        var token: Int32 = NOTIFY_TOKEN_INVALID
        let once = Settle.Once()
        let got = await withCheckedContinuation { (c: CheckedContinuation<Bool, Never>) in
            once.continuation = c
            notify_register_dispatch(name(event), &token, DispatchQueue.main) { _ in
                MainActor.assumeIsolated { once.resume(true) }
            }
            first()
            DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { once.resume(false) }
        }
        notify_cancel(token)
        return got
    }

    /// Writes Documents/<name> (empty): the script watching the folder sees it at once.
    static func tell(_ name: String) {
        let url = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent(name)
        try? Data().write(to: url)
    }
}
