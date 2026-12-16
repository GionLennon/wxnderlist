import SwiftUI
import UIKit
import WxCore

/// Settings ▸ Send Diagnostic Report (docs/diagnostics.md): the report first, as plain text you
/// can read and select, with Send and Cancel; then the code it got, or why it couldn't go with
/// the report still there to copy. What it says is WxCore's `DiagnosticReport`; it draws from
/// the session's `diagnostic…` state only.
struct DiagnosticReportSheet: View {
    @Environment(Session.self) var session

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 12) {
                if let code = session.diagnosticCode {
                    Text(DiagnosticReport.sent(code: code, support: session.diagnosticSupport)).font(.headline).textSelection(.enabled)
                } else if let problem = session.diagnosticProblem {
                    Text(problem).foregroundStyle(.red)
                    Text(DiagnosticReport.copyInstead(support: session.diagnosticSupport)).font(.footnote).foregroundStyle(.secondary)
                } else {
                    Text(DiagnosticReport.intro).font(.subheadline).foregroundStyle(.secondary)
                }
                ScrollView {
                    Text(session.diagnosticText ?? "")
                        .font(.system(.caption, design: .monospaced))
                        // Its own design, over the theme's (a serif theme sets one for the whole app).
                        .fontDesign(.monospaced)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(10)
                        .accessibilityIdentifier("diagnostic-report-text")
                }
                .background(RoundedRectangle(cornerRadius: 8).fill(Color(.secondarySystemBackground)))
                if session.diagnosticProblem != nil {
                    Button(DiagnosticReport.copyButton) { UIPasteboard.general.string = session.diagnosticText }
                        .buttonStyle(.bordered)
                }
            }
            .padding()
            .onAppear { session.diagnosticSheetShown = true }
            .onDisappear { session.diagnosticSheetShown = false }
            .navigationTitle(DiagnosticReport.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(session.diagnosticCode == nil ? "Cancel" : "Done") { session.closeDiagnosticReport() }
                }
                if session.diagnosticCode == nil {
                    ToolbarItem(placement: .confirmationAction) {
                        Button(DiagnosticReport.sendButton) { Task { await session.sendDiagnosticReport() } }
                            .disabled(session.diagnosticSending)
                            .accessibilityIdentifier("diagnostic-send")
                    }
                }
            }
        }
    }
}

extension Session {
    /// Opens the report: made now, from the store, sync and this screen, and shown before anything is sent.
    func openDiagnosticReport() async {
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        let window = scene?.windows.first { $0.isKeyWindow } ?? scene?.windows.first
        let size = window.map { DiagnosticReport.Size($0.bounds.width, $0.bounds.height) }
        let screen = scene.map { DiagnosticReport.Size($0.screen.bounds.width, $0.screen.bounds.height) }
        let facts = await DiagnosticReport.gather(platform: UIDevice.current.userInterfaceIdiom == .pad ? "iPadOS" : "iOS",
                                                  server: account.server, store: store, coordinator: coordinator,
                                                  status: status, window: size, screen: screen)
        diagnosticCode = nil
        diagnosticProblem = nil
        diagnosticSupport = nil
        diagnosticText = DiagnosticReport.text(from: facts)
    }

    /// Send: the text as shown.
    func sendDiagnosticReport() async {
        guard let text = diagnosticText, !diagnosticSending else { return }
        diagnosticSending = true
        defer { diagnosticSending = false }
        do {
            let receipt = try await engine.sendDiagnosticReport(text)
            diagnosticCode = receipt.code
            diagnosticSupport = receipt.support
            diagnosticProblem = nil
        } catch {
            DiagnosticLog.shared.record("diagnostic", error: error)
            diagnosticSupport = DiagnosticReport.support(in: error)
            diagnosticProblem = Session.describe(error)
        }
    }

    func closeDiagnosticReport() {
        diagnosticText = nil
        diagnosticCode = nil
        diagnosticProblem = nil
        diagnosticSupport = nil
    }
}
