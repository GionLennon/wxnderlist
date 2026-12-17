import SwiftUI
import WxCore

/// Settings ▸ Devices & Security: your signed-in devices (sign any of them out) and
/// what's happened to your account.
struct SecurityView: View {
    @Environment(Session.self) var session
    @State private var devices: [Device] = []
    @State private var events: [SecurityEvent] = []
    @State private var error: String?

    var body: some View {
        List {
            AddDeviceSection()
            Section {
                ForEach(devices) { d in
                    VStack(alignment: .leading) {
                        Text(d.name)
                        Text(d.lastUsedAt.map { "Last used \($0.shortTimestamp)" } ?? "Signed in \(d.createdAt?.shortTimestamp ?? "")").font(.caption).foregroundStyle(.secondary)
                    }
                    .swipeActions { Button("Sign Out", role: .destructive) { revoke(d) }.tint(.red) }
                    .contextMenu { Button("Sign Out", systemImage: "rectangle.portrait.and.arrow.right", role: .destructive) { revoke(d) } }
                }
            } header: {
                Heading("Devices")
            } footer: {
                Text("Swipe or press and hold to sign a device out. Devices unused for 90 days are signed out automatically.")
            }
            Section(heading: "Recent activity") {
                ForEach(events) { e in
                    VStack(alignment: .leading) {
                        Text(e.text)
                        Text(e.createdAt.shortTimestamp).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            if let error { Text(error).foregroundStyle(.red) }
        }
        .navigationTitle("Devices & Security")
        .task { await load() }
        .refreshable { await load() }
    }

    func load() async {
        do {
            devices = try await session.engine.devices()
            events = try await session.engine.securityEvents()
            error = nil
        } catch {
            self.error = String(localized: "Needs a connection to the server.")
        }
    }

    func revoke(_ d: Device) {
        Task {
            try? await session.engine.revokeDevice(d.id)
            await load()
        }
    }
}
