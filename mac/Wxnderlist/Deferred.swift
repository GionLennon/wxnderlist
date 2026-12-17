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

extension Notification.Name {
    static let deferredDidFinish = Notification.Name("WxDeferredDidFinish")
    /// Save what's typed now (AppModel.finishEditing).
    static let finishEditing = Notification.Name("WxFinishEditing")
}
