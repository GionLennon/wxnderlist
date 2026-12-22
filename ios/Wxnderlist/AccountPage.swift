import PhotosUI
import SwiftUI
import WxCore

/// Settings ▸ Account: you, your emails, where you're signed in, and your data.
struct AccountSettings: View {
    var app: AppState { .instance }
    @CurrentSession var session
    @State private var signingOut = false

    var body: some View {
        let _ = session.version
        Form {
            Section { AccountHeader() }.listRowBackground(Color.clear).listRowInsets(EdgeInsets())
            if session.isGuest { KeepAccountSection() } else { AccountEmailsSection() }
            SignedInOnSection()
            YourDataSection()
            SettingsCard {
                // A guest can't get back in: another question (SettingsView).
                Button("Sign Out") { if session.isGuest { session.askToLeave = true } else { signingOut = true } }
                    .confirmationDialog("Sign out?", isPresented: $signingOut, titleVisibility: .visible) {
                        Button("Sign Out", role: .destructive) { Task { await app.signOut() } }
                    } message: {
                        Text("Changes that haven't synced yet are lost, and this device forgets your lists until you sign in again.")
                    }
                Button("Delete Account", role: .destructive) { session.askToDeleteAccount = true }
            }
        }
        // Again when something of the account's changes while it's open.
        .task(id: session.version) { await session.reloadDevices() }
        // A device signed in or out, an email added elsewhere: not in the store, so the server says so.
        .onReceive(NotificationCenter.default.publisher(for: .wxAccountChanged).receive(on: RunLoop.main)) { _ in
            Task { await session.reloadDevices(); await session.reloadAccountEmails() }
        }
        .refreshable { await session.reloadDevices(); await session.reloadAccountEmails() }
    }
}

/// Your picture (tap to change or remove it), name and email.
struct AccountHeader: View {
    @CurrentSession var session
    @State private var picture: PhotosPickerItem?
    @State private var choosing = false

    var body: some View {
        VStack(spacing: 8) {
            // With a picture there's something to remove, so a tap asks which; without one it goes straight to Photos.
            Group {
                if hasPicture {
                    Menu {
                        Button { choosing = true } label: { Label("Change Picture", icon: "camera") }
                        Button(role: .destructive) {
                            session.perform { try await $0.removeAvatar() }
                        } label: { Label("Remove Picture", icon: "trash") }
                    } label: { face }
                } else {
                    Button { choosing = true } label: { face }
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Change Picture")
            .accessibilityIdentifier("change-picture")
            .photosPicker(isPresented: $choosing, selection: $picture, matching: .images)
            ProfileNameField()
            if !session.isGuest { Text(session.email).font(.footnote).foregroundStyle(.secondary) }
        }
        .frame(maxWidth: .infinity)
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
    }

    private var hasPicture: Bool {
        _ = session.version
        return ((try? session.store.fetch(UserRecord.self, id: session.me)) ?? nil)?.avatarKey != nil
    }

    private var face: some View {
        AvatarView(userID: session.me, size: 72)
            .overlay(alignment: .bottomTrailing) {
                WxImage("camera.fill", size: .iconMeta).foregroundStyle(Color(.label))
                    .frame(width: 22, height: 22)
                    .background(Color(.secondarySystemGroupedBackground), in: Circle())
                    .overlay(Circle().stroke(Color(.separator), lineWidth: 0.5))
                    .offset(x: 2, y: 2)
            }
    }
}

/// What this device calls itself when it signs in ("iPhone 16 Pro"), for Signed in on.
enum ThisDevice {
    static let name: String = {
        var system = utsname()
        uname(&system)
        let model = withUnsafeBytes(of: &system.machine) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
        return Device.name(model: model)
    }()

    /// This app's own (DeviceID), in the Keychain, which outlasts deleting the app. It stays on
    /// this phone: one set up from its backup is another device.
    static var id: String? { DeviceID.kept(read: readID, write: writeID) }

    private static var item: [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: "device-id", kSecAttrAccount: Bundle.main.bundleIdentifier ?? ""]
    }

    private static func readID() -> String? {
        var found: CFTypeRef?
        guard SecItemCopyMatching(item.merging([kSecReturnData: true]) { $1 } as CFDictionary, &found) == errSecSuccess else { return nil }
        return (found as? Data).map { String(decoding: $0, as: UTF8.self) }
    }

    private static func writeID(_ id: String) throws {
        SecItemDelete(item as CFDictionary)
        let new: [CFString: Any] = [kSecValueData: Data(id.utf8), kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]
        let status = SecItemAdd(item.merging(new) { $1 } as CFDictionary, nil)
        guard status == errSecSuccess else { throw NSError(domain: NSOSStatusErrorDomain, code: Int(status)) }
    }
}

/// This device, the others (each opens a page with Sign Out), another one, and the account's log.
struct SignedInOnSection: View {
    @CurrentSession var session

    var body: some View {
        SettingsCard {
            ForEach(Device.listed(session.devices ?? [])) { device in
                if device.current {
                    let pad = UIDevice.current.userInterfaceIdiom == .pad
                    LabeledContent { Text("This device") } label: { Label(pad ? "This iPad" : "This iPhone", icon: pad ? "ipad" : "iphone") }
                } else {
                    NavigationLink { DeviceView(device: device) } label: {
                        LabeledContent { Text(device.lastUsed()) } label: { Label(device.name, icon: device.kind.symbol) }
                    }
                }
            }
            if let problem = session.devicesProblem { Text(problem).foregroundStyle(.secondary) }
            NavigationLink { AddDeviceView() } label: { Label("Add a Device", icon: "plus") }
                .accessibilityIdentifier("add-device")
            NavigationLink { RecentSignInsView() } label: { Label("Recent Sign-ins", icon: "clock") }
        } header: { Text("Signed in on") }
    }
}

/// One of your other devices.
struct DeviceView: View {
    @CurrentSession var session
    @Environment(\.dismiss) var dismiss
    let device: Device
    @State private var asking = false

    var body: some View {
        Form {
            SettingsCard {
                LabeledContent("Last used", value: device.lastUsed())
                if let since = device.createdAt { LabeledContent("Signed in", value: since.shortTimestamp) }
            }
            SettingsCard {
                Button("Sign Out", role: .destructive) { asking = true }
                    .confirmationDialog("Sign out “\(device.name)”?", isPresented: $asking, titleVisibility: .visible) {
                        Button("Sign Out", role: .destructive) {
                            Task {
                                do {
                                    try await session.engine.revokeDevice(device.id)
                                    await session.reloadDevices()
                                    dismiss()
                                } catch { session.showToast(Session.describe(error)) }
                            }
                        }
                    } message: { Text("That device stops syncing right away and has to sign in again.") }
            }
        }
        .navigationTitle(device.name)
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// What's happened to your account, newest first.
struct RecentSignInsView: View {
    @CurrentSession var session
    @State private var events: [SecurityEvent] = []
    @State private var problem: String?

    var body: some View {
        List {
            SettingsCard {
                ForEach(events) { event in
                    VStack(alignment: .leading) {
                        Text(event.text)
                        Text(event.createdAt.shortTimestamp).font(.caption).foregroundStyle(.secondary)
                    }
                }
                if let problem { Text(problem).foregroundStyle(.secondary) }
            } footer: {
                Text("Devices unused for 90 days are signed out automatically. If you don't recognize one, sign it out.")
            }
        }
        .navigationTitle("Recent Sign-ins")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: session.version) { await load() }
        .refreshable { await load() }
    }

    func load() async {
        do {
            events = try await session.engine.securityEvents()
            problem = nil
        } catch { if events.isEmpty { problem = "Needs a connection to the server." } }
    }
}

struct YourDataSection: View {
    @CurrentSession var session

    var body: some View {
        let _ = session.version
        SettingsCard {
            NavigationLink { ServerView() } label: {
                LabeledContent { Text(URL(string: session.account.server)?.host() ?? session.account.server) } label: { Label("Server", icon: "server.rack") }
            }
            .accessibilityIdentifier("server")
            BackupRow()
            ExportRow()
            NavigationLink { Form { ImportSection() }.navigationTitle("Import").navigationBarTitleDisplayMode(.inline) } label: {
                Label("Import", icon: "square.and.arrow.down")
            }
            if !BlockedPeople.rows(session.store).isEmpty {
                NavigationLink { BlockedPeopleView() } label: { Label(BlockedPeople.title, icon: "hand.raised") }
                    .accessibilityIdentifier("blocked-people")
            }
        } header: { Text("Your data") }
    }
}

/// The server you're signed in to, and changing to another.
struct ServerView: View {
    var app: AppState { .instance }
    @CurrentSession var session
    @State private var switching = false

    var body: some View {
        Form {
            SettingsCard {
                LabeledContent("Address", value: session.account.server)
                Button("Sign In to Another Server…") { switching = true }
                    .confirmationDialog("Sign in to another server?", isPresented: $switching, titleVisibility: .visible) {
                        Button("Sign Out and Switch", role: .destructive) { Task { await app.signOut(toAnotherServer: true) } }
                    } message: {
                        Text("This device forgets your lists here; anything not synced yet is lost.")
                    }
            } footer: {
                Text("Self-hosting? Sign in to your own server. This device forgets its lists (changes it hasn't synced yet are lost) and signs in fresh.")
            }
        }
        .navigationTitle("Server")
        .navigationBarTitleDisplayMode(.inline)
    }
}

extension Session {
    func reloadDevices() async {
        do {
            devices = try await engine.devices()
            devicesProblem = nil
        } catch { if devices == nil, !Task.isCancelled { devicesProblem = "Needs a connection to the server." } }
    }
}
