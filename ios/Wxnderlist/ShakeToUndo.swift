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

/// Shake to undo, as everywhere on iPhone: a shake asks whether to take back the last delete, tick or
/// star (the last 20 are kept). Nothing happens when there is nothing to take back.
struct ShakeToUndo: ViewModifier {
    let session: Session
    @State private var message: String?

    func body(content: Content) -> some View {
        content
            .onReceive(NotificationCenter.default.publisher(for: .deviceDidShake)) { _ in
                message = session.nextUndoMessage
            }
            .alert("Undo?", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
                Button("Undo") { session.undoNextStep() }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text(message ?? "")
            }
    }
}

extension View {
    func shakeToUndo(_ session: Session) -> some View { modifier(ShakeToUndo(session: session)) }
}
