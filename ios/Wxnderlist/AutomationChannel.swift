#if DEBUG
import Foundation
import notify
import WxCore

extension Automation {
    /// A check drives the app while it runs (launched once with WX_CHANNEL), instead of
    /// launching it again for every scenario: it writes Documents/automation-command.json
    /// and posts `app.wx.automation.command`; the app does what it says and writes its
    /// report and Documents/automation-drawn, as a launch would.
    ///
    /// Starting over is the app's own Sign Out and sign-in: nothing of the last account
    /// stays (its store, reminders, open folders, the views). The state oracles check
    /// that it's so: what's drawn after a reset is what a cold launch draws. (Their cold
    /// launch is a real one: building the session and views again in a running app isn't
    /// the same, UIKit's search field kept the system font in a serif theme.)
    @MainActor enum Channel {
        struct Command: Decodable {
            var email: String
            var name: String?
            /// Start over: Sign Out, then sign `email` in afresh (also when it's another account).
            var reset: Bool
            var route: String?
            var actions: String
        }

        private static var token: Int32 = NOTIFY_TOKEN_INVALID
        private static var documents: URL { FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0] }

        static func start(_ app: AppState) {
            guard env["WX_CHANNEL"] != nil, token == NOTIFY_TOKEN_INVALID else { return }
            notify_register_dispatch(ScriptSignal.name("command"), &token, DispatchQueue.main) { _ in
                MainActor.assumeIsolated { Task { await take(app) } }
            }
            ScriptSignal.tell("automation-ready")
            // reminders_ring asks first: does iOS's notification service take this app's?
            guard env["WX_PROBE_NOTIFICATIONS"] != nil else { return }
            Task { write(await Notifications.shared.takesOne() ? "taken" : "refused", to: "automation-notifications") }
        }

        /// The step the automation is on (Documents/automation-step): a check that gives up says where it stopped.
        static func note(step: String) {
            if env["WX_CHANNEL"] != nil { write(step, to: "automation-step") }
        }

        private static func write(_ text: String, to name: String) {
            try? Data(text.utf8).write(to: documents.appendingPathComponent(name), options: .atomic)
        }

        private static func take(_ app: AppState) async {
            let url = documents.appendingPathComponent("automation-command.json")
            guard let data = try? Data(contentsOf: url) else { return }
            try? FileManager.default.removeItem(at: url)
            guard let command = try? JSONDecoder().decode(Command.self, from: data) else {
                return finish(problem: "a command the app couldn't read: \(String(decoding: data, as: UTF8.self))")
            }
            await perform(command, app)
        }

        private static func perform(_ c: Command, _ app: AppState) async {
            DetailMeasure.frames = [:]
            // "guest" is whoever tried it without an account (the server picked their address).
            let same = app.session.map { c.email == "guest" ? $0.isGuest : $0.account.email == c.email } ?? false
            if c.reset || !same {
                let old = app.session
                await app.signOut()
                await old?.stop()
                app.signInError = nil
                await Settle.drain()
                await signIn(app, email: c.email, name: c.name)
            }
            guard let session = app.session else {
                return finish(problem: app.signInError ?? "no one is signed in")
            }
            // The home screen for this session is up before the steps (as at launch).
            await Settle.drain()
            await run(session, Script(route: c.route, actions: c.actions))
        }

        /// No session to run in: a report saying why, and the screen as it is.
        private static func finish(problem: String) {
            let report: JSONValue = .object(["automation_problems": .array([.string(problem)])])
            try? JSONEncoder().encode(report).write(to: documents.appendingPathComponent("automation-report.json"), options: .atomic)
            ScriptSignal.tell("automation-drawn")
        }
    }
}
#endif
