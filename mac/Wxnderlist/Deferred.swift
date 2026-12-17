import Foundation

/// Work the app has put off for a moment: a page saved once typing stops, a click
/// waiting to see whether it's a double-click, a sharing panel asking for its link.
/// Only the checks read it (Settle): a step goes on once none is left, the moment
/// the last one is done, instead of after a guessed pause.
@MainActor enum Deferred {
    private(set) static var count = 0

    static func begin() { count += 1 }

    static func end() {
        count = max(0, count - 1)
        if count == 0 { NotificationCenter.default.post(name: .deferredDidFinish, object: nil) }
    }

    /// `DispatchQueue.main.asyncAfter`, counted until it has run (or found itself cancelled).
    static func after(_ seconds: TimeInterval, _ item: DispatchWorkItem) {
        begin()
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) {
            if !item.isCancelled { item.perform() }
            end()
        }
    }
}

/// Dialogs and menus opened from inside a Task or a queued block run from the run loop instead.
/// Run inside a main-queue job, their wait holds that queue: nothing else the app queued (a sync's
/// changes, a redraw, what follows the dialog) runs until the dialog is closed.
@MainActor enum Dialog {
    /// Shows it and gives back what it returns (`{ alert.runModal() }`).
    /// Counted (Deferred) until it's closed.
    static func run<T>(_ show: @escaping @MainActor () -> T) async -> T {
        Deferred.begin()
        return await withCheckedContinuation { done in
            RunLoop.main.perform {
                MainActor.assumeIsolated {
                    let answer = show()
                    Deferred.end()
                    done.resume(returning: answer)
                }
            }
        }
    }

    /// Shows it without waiting for it: a dialog that only tells something.
    static func show(_ show: @escaping @MainActor () -> Void) {
        Deferred.begin()
        RunLoop.main.perform { MainActor.assumeIsolated { show(); Deferred.end() } }
    }
}

extension Notification.Name {
    static let deferredDidFinish = Notification.Name("WxDeferredDidFinish")
    /// Save what's typed now (AppModel.finishEditing).
    static let finishEditing = Notification.Name("WxFinishEditing")
}
