import PhotosUI
import SwiftUI
import WxCore

/// A page of Settings. `Session.settingsPath` has the ones open, so a fresh launch can draw any of them.
enum SettingsPage: String, Hashable, CaseIterable {
    case general, lists, appearance, notifications, agents, account
    case tipJar = "tip-jar"

    /// The root's first six rows; the tip jar is under Support.
    static let sections: [SettingsPage] = [.general, .lists, .appearance, .notifications, .agents, .account]

    var title: LocalizedStringKey {
        switch self {
        case .general: "General"
        case .lists: "Lists"
        case .appearance: "Appearance"
        case .notifications: "Notifications"
        case .agents: "Agents"
        case .account: "Account"
        case .tipJar: "Tip Jar"
        }
    }

    var symbol: String {
        switch self {
        case .general: "slider.horizontal.3"
        case .lists: "checklist"
        case .appearance: "swatchpalette"
        case .notifications: "bell"
        case .agents: "link"
        case .account: "person.crop.circle"
        case .tipJar: "heart"
        }
    }

    var tile: Color {
        switch self {
        case .general: .gray
        case .lists: .blue
        case .appearance: .purple
        case .notifications: .red
        case .agents: .teal
        case .account: .indigo
        case .tipJar: .pink
        }
    }
}

/// The app's Settings: a page for each part, like the Mac's panes, then Support.
struct SettingsView: View {
    @Environment(AppState.self) var app
    @Environment(Session.self) var session
    @Environment(\.dismiss) var dismiss
    @State private var tipJar = false

    var body: some View {
        let _ = session.version
        NavigationStack(path: Bindable(session).settingsPath) {
            List {
                Section {
                    ForEach(SettingsPage.sections, id: \.self) { page in
                        NavigationLink(value: page) { Label { Text(page.title) } icon: { SettingsTile(page: page) } }
                            .accessibilityIdentifier("settings-\(page.rawValue)")
                    }
                }
                Section("Support") {
                    Button("Share Diagnostic Report") { Task { await session.openDiagnosticReport() } }
                        .accessibilityIdentifier("diagnostic-report")
                    if tipJar { NavigationLink("Tip Jar", value: SettingsPage.tipJar) }
                }
            }
            .task { tipJar = await session.engine.tipJarEnabled() }
            .navigationTitle("Settings")
            .toolbar { ToolbarItem { Button("Done") { dismiss() } } }
            .navigationDestination(for: SettingsPage.self) { page in
                Group {
                    switch page {
                    case .general: GeneralSettings()
                    case .lists: ListSettings()
                    case .appearance: AppearanceSettings()
                    case .notifications: NotificationSettings()
                    case .agents: AgentsView()
                    case .account: AccountSettings()
                    case .tipJar: Form { TipJarSection() }
                    }
                }
                .navigationTitle(page.title)
                .navigationBarTitleDisplayMode(.inline)
            }
        }
        // On the whole sheet, not a page or its row: a lazy Form's rows below the fold aren't built, nor their prompts.
        .modifier(DeleteAccountPrompts())
        .modifier(KeepAccountPrompts())
        .sheet(isPresented: Binding(get: { session.diagnosticText != nil }, set: { if !$0 { session.closeDiagnosticReport() } })) {
            DiagnosticReportSheet()
        }
        .confirmationDialog("Sign out and lose everything?", isPresented: Bindable(session).askToLeave, titleVisibility: .visible) {
            Button("Sign Out and Lose It", role: .destructive) { Task { await app.signOut() } }
        } message: {
            Text("This account has no email, so there's no way back into it. Add your email first to keep your lists.")
        }
        // The system's own colours, whatever the theme: blue buttons, grey choices, green switches.
        .tint(nil as Color?)
        // A sheet keeps the light or dark it opened in unless it's told.
        .preferredColorScheme(session.swatch.colorScheme)
    }
}

/// A root row's icon: white on its colour, like the Settings app's.
struct SettingsTile: View {
    let page: SettingsPage

    var body: some View {
        Image(systemName: page.symbol)
            .font(.system(size: 15, weight: .medium))
            .foregroundStyle(.white)
            .frame(width: 30, height: 30)
            .background(page.tile, in: RoundedRectangle(cornerRadius: 7))
    }
}

// MARK: - A setting's control: drawn from the store, written as it's changed

struct SettingPicker: View {
    @Environment(Session.self) var session
    let title: LocalizedStringKey
    let key: String
    let options: [SettingOptions.Option]
    /// A line under the first choice (the theme's own font, then the others).
    var firstApart = false

    var body: some View {
        let _ = session.version
        Picker(title, selection: Binding(get: { (try? session.store.setting(key)) ?? "" }, set: { value in session.perform { try await $0.setSetting(key, value) } })) {
            if firstApart {
                Section { choices(options.prefix(1)) }
                Section { choices(options.dropFirst()) }
            } else {
                choices(options[...])
            }
        }
    }

    func choices(_ options: ArraySlice<SettingOptions.Option>) -> some View {
        ForEach(options, id: \.value) { Text(LocalizedStringKey($0.label)).tag($0.value) }
    }
}

struct SettingToggle: View {
    @Environment(Session.self) var session
    let title: LocalizedStringKey
    let key: String

    var body: some View {
        let _ = session.version
        Toggle(title, isOn: Binding(get: { (try? session.store.setting(key)) == "true" }, set: { on in session.perform { try await $0.setSetting(key, on ? "true" : "false") } }))
    }
}

// MARK: - The pages

struct GeneralSettings: View {
    @Environment(Session.self) var session

    var body: some View {
        let _ = session.version
        Form {
            Section {
                // The add field is at the top, so new to-dos go there unless you say otherwise.
                SettingPicker(title: "Add to", key: "new_todo_position", options: SettingOptions.newTodos)
                SettingToggle(title: "Suggest dates as I type", key: "smart_dates")
            } header: { Text("New to-dos") } footer: { Text("Try “Call Sam tomorrow at 5pm”.") }
            Section("Calendar") {
                SettingPicker(title: "Week starts on", key: "start_week", options: SettingOptions.weekStart)
            }
            Section {
                // This device: Safari's "Add to Wxnderlist" button keeps a snapshot of the page.
                Toggle("Save page snapshots", isOn: Binding(get: { SharedInbox.snapshotsOn }, set: { SharedInbox.snapshotsOn = $0; session.version += 1 }))
            } header: { Text("Safari") } footer: { Text("Keep a copy of each page you capture from Safari.") }
        }
    }
}

struct ListSettings: View {
    @Environment(Session.self) var session

    var body: some View {
        let _ = session.version
        Form {
            Section {
                ForEach(Store.SmartList.allCases, id: \.self) { kind in
                    HStack {
                        Image(systemName: kind.symbol).foregroundStyle(session.swatch.navIcon).frame(width: 32).accessibilityHidden(true)
                        SettingPicker(title: LocalizedStringKey(kind.title), key: "smart_list.\(kind.rawValue)", options: SettingOptions.smartList)
                    }
                }
            } header: { Text("Show in sidebar") } footer: { Text("Automatic shows a list only when it has to-dos.") }
        }
    }
}

struct AppearanceSettings: View {
    @Environment(Session.self) var session

    var body: some View {
        let _ = session.version
        let appearance = session.appearance
        Form {
            Section("Appearance") {
                SettingPicker(title: "Mode", key: "appearance", options: SettingOptions.appearance)
                SettingPicker(title: "Font", key: "font", options: SettingOptions.font, firstApart: true)
            }
            Section {
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(ThemePreview.phone.card.width), spacing: ThemePreview.gridGap), count: 2), spacing: ThemePreview.gridGap) {
                    ForEach(Theme.all) { theme in
                        Button { session.perform { try await $0.chooseTheme(theme.name) }; if appearance.soundOn { ThemeSoundPlayer.shared.play(theme.sound) } } label: {
                            ThemeCard(theme: theme, dark: session.swatch.dark, selected: theme.name == appearance.theme.name)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .frame(maxWidth: .infinity)
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
            }
            Section("Sound") {
                SettingToggle(title: "Completion sound", key: "sounds")
                Button("Preview sound") { ThemeSoundPlayer.shared.play(appearance.sound) }
            }
        }
    }
}

struct NotificationSettings: View {
    @Environment(Session.self) var session
    @Environment(\.scenePhase) private var phase
    /// Push notifications on this iPhone (PushSetting): what it does now, and what's left to do.
    @State private var push: (status: PushSetting.Status, action: PushSetting.Action?) = (.connecting, nil)

    var body: some View {
        Form {
            Section {
                if let action = push.action {
                    Button { Notifications.perform(action, transport: session.transport) } label: {
                        HStack {
                            LabeledContent("Push notifications", value: Notifications.words(push.status))
                            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                        }
                    }
                    .tint(.primary)
                    .accessibilityHint(Notifications.title(action))
                } else {
                    LabeledContent("Push notifications", value: Notifications.words(push.status))
                }
                SettingToggle(title: "Email me when I’m away", key: "email_notifications")
            } header: { Text("Delivery") } footer: { Text("Email arrives only when Wxnderlist is closed on all devices.") }
            .task { await refreshPush() }
            .onReceive(NotificationCenter.default.publisher(for: .pushDidChange)) { _ in Task { await refreshPush() } }
            .onChange(of: phase) { _, phase in if phase == .active { Task { await refreshPush() } } }
            Section {
                SettingToggle(title: "Reminders", key: "notify_reminders")
                SettingToggle(title: "Comments and mentions", key: "notify_comments")
                SettingToggle(title: "Shared list activity", key: "notify_activity")
            } header: { Text("Notify me about") } footer: { Text("These choices apply to both push and email.") }
            Section("Badge") {
                SettingPicker(title: "App badge", key: "badge", options: SettingOptions.badge)
            }
            Section {
                Button("Subscribe in Calendar", systemImage: "calendar") { Task { await subscribe() } }
            } header: { Text("Calendar") } footer: { Text("Dated to-dos appear as all-day events. Subscribing again replaces the previous link.") }
        }
    }

    func refreshPush() async {
        let transport = session.transport
        push = PushSetting.state(permission: await Notifications.permission(), serverOn: await transport.pushOn,
                                 wanted: PushSetting.wanted, registered: await transport.pushRegistered)
    }

    func subscribe() async {
        do {
            let url = try await session.engine.calendarFeedURL()
            guard var parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return }
            parts.scheme = "webcal"
            if let webcal = parts.url { await UIApplication.shared.open(webcal) }
        } catch { session.showToast(Session.describe(error)) }
    }
}

struct AccountSettings: View {
    @Environment(AppState.self) var app
    @Environment(Session.self) var session
    @State private var switchingServer = false
    @State private var picture: PhotosPickerItem?

    var body: some View {
        let _ = session.version
        Form {
            if session.isGuest { KeepAccountSection() } else { AccountEmailsSection() }
            Section(heading: "Profile") {
                HStack {
                    AvatarView(userID: session.me, size: 44)
                    PhotosPicker("Change Picture", selection: $picture, matching: .images)
                }
                ProfileNameField()
            }
            .onChange(of: picture) { _, item in
                guard let item else { return }
                Task {
                    if let data = try? await item.loadTransferable(type: Data.self) {
                        let url = FileManager.default.temporaryDirectory.appendingPathComponent("avatar-\(UUIDv7.generate()).jpg")
                        let jpeg = UIImage(data: data)?.jpegData(compressionQuality: 0.85) ?? data
                        if (try? jpeg.write(to: url)) != nil { try? await session.engine.setAvatar(imageAt: url.path, contentType: "image/jpeg"); await session.coordinator.nudge() }
                    }
                    picture = nil
                }
            }
            Section { NavigationLink("Devices & Security") { SecurityView() } } footer: { Text("Signed-in devices and recent account activity.") }
            Section { NavigationLink(BlockedPeople.title) { BlockedPeopleView() }.accessibilityIdentifier("blocked-people") } footer: { Text(BlockedPeople.explanation) }
            BackupSection()
            ExportSection()
            ImportSection()
            Section {
                LabeledContent("Server", value: session.account.server)
                Button("Sign In to Another Server…") { switchingServer = true }
            } footer: {
                Text("Self-hosting? Sign in to your own server. This device forgets its lists (changes it hasn't synced yet are lost) and signs in fresh.")
            }
            .confirmationDialog("Sign in to another server?", isPresented: $switchingServer, titleVisibility: .visible) {
                Button("Sign Out and Switch", role: .destructive) { Task { await app.signOut(toAnotherServer: true) } }
            } message: {
                Text("This device forgets your lists here; anything not synced yet is lost.")
            }
            Section(session.isGuest ? "No email yet" : session.email) {
                // A guest can't get back in, so ask first.
                Button("Sign Out", role: .destructive) { if session.isGuest { session.askToLeave = true } else { Task { await app.signOut() } } }
            }
            DeleteAccountSection()
        }
    }
}
