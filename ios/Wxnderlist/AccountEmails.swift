import AuthenticationServices
import SwiftUI
import WxCore

/// Settings ▸ Emails: every email on the account (each signs in, and invitations
/// to any of them find you), remove any but the last, and two rows that push
/// their own screens: Add Another Email (by an emailed link) and Sign in with
/// Apple (link an Apple ID). Wx.UserEmails on the server. Asked for when Settings
/// opens; what it shows lives in Session, so the pushed screens and this section
/// draw the same thing.
struct AccountEmailsSection: View {
    @Environment(Session.self) var session
    @State private var removing: String?

    var body: some View {
        let emails = session.accountEmails
        Section {
            ForEach(emails?.emails ?? [AccountEmails.Email(email: session.email, main: true)]) { email in
                HStack {
                    Text(email.email)
                    if email.main, (emails?.emails.count ?? 1) > 1 {
                        Text("main").foregroundStyle(.secondary).font(.footnote)
                    }
                    Spacer()
                    if emails?.canRemove == true {
                        Button("Remove", role: .destructive) { removing = email.email }.buttonStyle(.borderless)
                    }
                }
            }
            if emails?.canAdd == true {
                NavigationLink("Add Another Email") { AddEmailView() }
            }
            if let message = session.emailsMessage { Text(message).font(.footnote).foregroundStyle(.secondary) }
        } header: {
            Heading("Emails")
        } footer: {
            Text("Each one signs you in, and invitations sent to any of them find you. Emails from Wxnderlist go to the first.")
        }
        .task {
            await session.reloadAccountEmails()
            await session.reloadSignInOptions()
        }
        .alert("Remove \(removing ?? "")?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } })) {
            Button("Remove", role: .destructive) { if let email = removing { Task { await session.removeAccountEmail(email) } } }
            Button("Cancel", role: .cancel) {}
        } message: { Text("It won't sign you in any more, and invitations sent to it won't find you.") }
        if session.offersApple {
            Section {
                if emails?.apple == true {
                    Label("Apple ID linked", systemImage: "checkmark.circle")
                } else {
                    NavigationLink { LinkAppleView() } label: { Label("Sign in with Apple", systemImage: "apple.logo") }
                }
            } footer: {
                Text("Link your Apple ID and Sign in with Apple finds this account, even with Hide My Email.")
            }
        }
    }
}

/// Settings ▸ Add Another Email: the email, "Email Me a Link", and what the
/// server said (a development server shows the link itself).
struct AddEmailView: View {
    @Environment(Session.self) var session

    var body: some View {
        @Bindable var session = session
        Form {
            Section {
                TextField("Email", text: $session.newEmail)
                    .textContentType(.emailAddress).keyboardType(.emailAddress).textInputAutocapitalization(.never).autocorrectionDisabled()
                    .submitLabel(.send)
                    .onSubmit { Task { await session.addAccountEmail() } }
                Button("Email Me a Link") { Task { await session.addAccountEmail() } }
                    .disabled(session.newEmail.trimmingCharacters(in: .whitespaces).isEmpty)
            } footer: {
                Text("We'll email it a link. Open the link to add the email to your account (it works for a day). Then it signs you in too, and invitations sent to it find you.")
            }
            if session.newEmailMessage != nil || session.newEmailDevLink != nil {
                Section {
                    if let message = session.newEmailMessage { Text(message) }
                    if let devLink = session.newEmailDevLink, let url = URL(string: session.account.server + devLink) {
                        // A server that doesn't send email shows the link (development).
                        Link("Open the link here", destination: url)
                    }
                }
            }
        }
        .navigationTitle("Add Another Email")
        .navigationBarTitleDisplayMode(.inline)
        // A fresh screen: nothing said yet (what's typed stays).
        .onAppear { session.newEmailMessage = nil; session.newEmailDevLink = nil }
    }
}

/// Settings ▸ Sign in with Apple: what linking an Apple ID does, and Apple's button.
struct LinkAppleView: View {
    @Environment(Session.self) var session
    /// What the last tap on Apple's button asked for.
    @State private var appleAsk: AppleAsk?
    @Environment(\.colorScheme) var colorScheme

    var body: some View {
        Form {
            Section {
                Text("Link your Apple ID to this account. Then Sign in with Apple, on this iPhone or any other device, finds this account and your lists, even if you choose Hide My Email.")
                Text("Your emails stay on the account and keep signing you in.")
                    .foregroundStyle(.secondary)
            }
            Section {
                if session.accountEmails?.apple == true {
                    Label("Apple ID linked", systemImage: "checkmark.circle")
                } else {
                    SignInWithAppleButton(.signIn) { request in
                        let ask = AppleAsk(server: session.account.server)
                        appleAsk = ask
                        request.requestedScopes = [.email]
                        request.nonce = ask.nonce
                    } onCompletion: { result in
                        let auth: ASAuthorization
                        switch result {
                        case .success(let a): auth = a
                        case .failure(let error): session.emailsMessage = appleSignInProblem(error); return
                        }
                        guard let credential = auth.credential as? ASAuthorizationAppleIDCredential,
                              let token = credential.identityToken.flatMap({ String(data: $0, encoding: .utf8) }) else {
                            session.emailsMessage = String(localized: "Apple didn't send a sign-in token.")
                            return
                        }
                        let secret = appleAsk?.secret ?? ""
                        Task { await session.linkApple(token, secret: secret) }
                    }
                    .signInWithAppleButtonStyle(colorScheme == .dark ? .white : .black)
                    .frame(height: 44).clipShape(Capsule()).listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
                }
            } footer: {
                if let message = session.emailsMessage { Text(message) }
            }
        }
        .navigationTitle("Sign in with Apple")
        .navigationBarTitleDisplayMode(.inline)
    }
}

extension Session {
    func reloadSignInOptions() async {
        guard let url = URL(string: account.server), let fresh = await EmailAuth.signInOptions(baseURL: url) else { return }
        signInOptions = fresh
    }

    func reloadAccountEmails() async {
        if let fresh = try? await engine.accountEmails() { accountEmails = fresh }
    }

    /// Add Another Email's button: the server emails a link to the address.
    func addAccountEmail() async {
        let email = newEmail.trimmingCharacters(in: .whitespaces)
        guard !email.isEmpty else { return }
        do {
            newEmailDevLink = try await engine.addAccountEmail(email)
            newEmailMessage = String(localized: "We sent a link to \(email). Open it to add it to your account (it works for a day).")
            newEmail = ""
        } catch {
            newEmailDevLink = nil
            newEmailMessage = Session.describe(error)
        }
    }

    func removeAccountEmail(_ email: String) async {
        do {
            try await engine.removeAccountEmail(email)
            emailsMessage = String(localized: "\(email) is off your account.")
            await reloadAccountEmails()
        } catch {
            emailsMessage = Session.describe(error)
        }
    }

    func linkApple(_ token: String, secret: String) async {
        do {
            try await engine.linkApple(identityToken: token, secret: secret)
            emailsMessage = nil
            await reloadAccountEmails()
        } catch {
            emailsMessage = Session.describe(error)
        }
    }
}
