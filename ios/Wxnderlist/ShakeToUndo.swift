import SwiftUI
import UIKit

extension Notification.Name {
    /// Posted when the device is shaken and nothing in front (a text field with its own undo) took it.
    static let deviceDidShake = Notification.Name("WxDeviceDidShake")
}

extension UIWindow {
    open override func motionEnded(_ motion: UIEvent.EventSubtype, with event: UIEvent?) {
        super.motionEnded(motion, with: event)
        if motion == .motionShake { NotificationCenter.default.post(name: .deviceDidShake, object: nil) }
    }
}

/// Shake to undo, as everywhere on iPhone: a shake asks whether to bring back the to-do deleted last
/// (the engine remembers the last 20 deletes). Nothing happens when there is nothing to bring back.
struct ShakeToUndo: ViewModifier {
    @Environment(Session.self) var session
    @State private var title: String?

    func body(content: Content) -> some View {
        content
            .onReceive(NotificationCenter.default.publisher(for: .deviceDidShake)) { _ in
                title = session.store.lastDeletedTitle()
            }
            .alert("Undo Delete?", isPresented: Binding(get: { title != nil }, set: { if !$0 { title = nil } })) {
                Button("Undo") { session.undoLastDelete() }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("“\(title ?? "")” comes back.")
            }
    }
}

extension View {
    func shakeToUndo() -> some View { modifier(ShakeToUndo()) }
}
