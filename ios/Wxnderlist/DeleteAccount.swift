import SwiftUI
import WxCore

/// Settings ▸ Account ▸ Delete Account. A code from your email confirms it, so a phone left
/// signed in can't delete you (an account with no email has only the question). Every step draws from session state (the question,
/// where the code went, what went wrong), so a fresh launch shows the same thing.
///
/// The question, the code prompt and any problem. They hang on the whole Settings
/// screen, not on the button: a list doesn't build rows that are off screen, so
/// they'd never show from down there.
struct DeleteAccountPrompts: ViewModifier {
    @Environment(Session.self) var session

    func body(content: Content) -> some View {
        @Bindable var session = session
        content
            .confirmationDialog(DeleteAccountQuestion.title, isPresented: $session.askToDeleteAccount, titleVisibility: .visible) {
                if session.isGuest {
                    Button("Delete Account", role: .destructive) { Task { await session.deleteGuestAccount() } }
                } else {
                    Button("Email Me a Code", role: .destructive) { Task { await session.requestAccountDeletion() } }
                }
            } message: {
                Text(DeleteAccountQuestion.message(isGuest: session.isGuest))
            }
            .alert("Enter the code from your email", isPresented: Binding(
                get: { session.deletionCodeSent != nil },
                set: { if !$0 { session.deletionCodeSent = nil } })) {
                TextField("123456", text: $session.deletionCode)
                    .keyboardType(.numberPad)
                    .textContentType(.oneTimeCode)
                Button("Delete Account", role: .destructive) { Task { await session.deleteAccount(code: session.deletionCode) } }
                Button("Cancel", role: .cancel) { session.deletionCodeSent = nil }
            } message: {
                Text("We sent a code to \(session.deletionCodeSent?.email ?? "your email"). Entering it deletes your account.")
            }
            .alert("Couldn't delete your account", isPresented: Binding(
                get: { session.deletionProblem != nil },
                set: { if !$0 { session.deletionProblem = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(session.deletionProblem ?? "")
            }
    }
}

extension Session {
    /// Step one: the server emails a code.
    func requestAccountDeletion() async {
        askToDeleteAccount = false
        do {
            let sent = try await engine.requestAccountDeletion()
            deletionCode = sent.devCode ?? ""
            deletionCodeSent = (sent.email, sent.devCode)
        } catch {
            deletionProblem = Session.describe(error)
        }
    }

    /// With no email there's no step two.
    func deleteGuestAccount() async {
        askToDeleteAccount = false
        do {
            try await engine.deleteGuestAccount()
            accountDeleted = true
        } catch {
            deletionProblem = Session.describe(error)
        }
    }

    /// Step two: the code deletes the account; the app then signs out (RootView).
    func deleteAccount(code: String) async {
        deletionCodeSent = nil
        do {
            try await engine.deleteAccount(code: code.trimmingCharacters(in: .whitespaces))
            accountDeleted = true
        } catch {
            deletionProblem = Session.describe(error)
        }
    }
}
