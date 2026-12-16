import ArgumentParser
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import WxCore

/// Load test: simulated people using the apps, in steps (1, 5, 10, 20, 50, 100 people).
///
/// Each person is a fresh app: an in-memory store, a socket, a sync engine and the
/// apps' own `SyncCoordinator` (a walk after each edit and each live update, and every
/// 30 seconds). In each step they all join one shared folder (the owner invites a few
/// admins, who invite the rest), then act at a person's pace for a while: add, complete,
/// rename and star to-dos, comment. Measured: how long until everyone else has a new
/// to-do (propagation), how long until the server has it (acknowledged), the first sync,
/// and every failed or limited sync. Then everyone syncs until quiet and each store must
/// equal what the server says that person can see (the convergence check). The owner
/// deletes the folder at the end of each step.
///
/// Production has no dev sign-in: pass `--accounts`, a file of lines `email user_id token`.
struct Load: AsyncParsableCommand {
    static let configuration = CommandConfiguration(abstract: "Load test: simulated people using the apps, in steps.")

    /// No default, not even WX_SERVER_URL: a load test is aimed on purpose, never at whatever's set.
    @Option(help: "The server to load, always given (for example --server http://localhost:4000).") var server: String?
    @Option(help: "A file of lines `email user_id token`. Without one, dev sign-in makes the people.") var accounts: String?
    @Option(help: "How many people in each step, comma-separated.") var steps = "1,5,10,20,50,100"
    @Option(help: "Seconds of activity in each step.") var seconds = 120
    @Option(help: "Mean seconds between one person's actions.") var pace = 20.0
    @Option(help: "Percent of people who keep the app open and receive everything but never act (most people, most of the time).") var idle = 0
    @Option(help: "Seconds over which everyone's sync after the activity is spread (a deploy's reconnects are 0-10 s); 0 is all at once.") var settleSpread = 10.0
    @Option(help: "Lists in each shared folder.") var lists = 5
    @Option(help: "People per shared folder; 0 puts everyone in one.") var groupSize = 0
    @Option(help: "With --group-size: the first this-many share one bigger folder (at most 100, the members limit).") var bigGroup = 0
    @Option(help: "Stores checked against the server at once at the end of a step.") var verifyAtOnce = 16
    @Option(help: "Seconds over which people open their apps at the start of a step.") var rampUp = 10.0
    @Option(help: "Append each step's results to this file (JSON lines).") var report: String?
    @Option var seed: UInt64 = UInt64(Date().timeIntervalSince1970)

    func validate() throws {
        guard let server, let url = URL(string: server), url.scheme == "http" || url.scheme == "https", url.host != nil else {
            throw ValidationError("Which server? A load test needs --server (for example --server http://localhost:4000); it never picks one itself.")
        }
    }

    func run() async throws {
        lineBufferStandardOutput()
        let server = server!
        let counts = steps.split(separator: ",").compactMap { Int($0.trimmingCharacters(in: .whitespaces)) }
        guard let most = counts.max() else { throw ValidationError("no steps") }
        let url = URL(string: server)!
        let people = try await loadAccounts(most, server: url)
        let shape = groupSize > 0 ? "folders of \(groupSize)" + (bigGroup > 0 ? " and one of \(bigGroup)" : "") : "one folder"
        print("\(people.count) people on \(server); steps \(counts); \(shape); \(seconds)s each, an action every \(pace)s on average" + (idle > 0 ? ", \(idle)% idle" : ""))
        var failed = false
        for (i, count) in counts.enumerated() {
            let step = LoadStep(server: url, people: Array(people.prefix(count)), seconds: seconds, pace: pace, idle: idle, settleSpread: settleSpread,
                                lists: lists, groupSize: groupSize, bigGroup: bigGroup, verifyAtOnce: verifyAtOnce,
                                rampUp: rampUp, seed: seed &+ UInt64(i))
            let result = await step.run()
            print(result.summary)
            if !result.ok { failed = true }
            if let report {
                let line = (try? String(data: JSONSerialization.data(withJSONObject: result.json, options: [.sortedKeys]), encoding: .utf8)) ?? "{}"
                if let handle = FileHandle(forWritingAtPath: report) ?? { FileManager.default.createFile(atPath: report, contents: nil); return FileHandle(forWritingAtPath: report) }() {
                    handle.seekToEndOfFile()
                    handle.write(Data((line + "\n").utf8))
                    try? handle.close()
                }
            }
        }
        if failed { throw ExitCode.failure }
    }

    func loadAccounts(_ count: Int, server: URL) async throws -> [Account] {
        if let accounts {
            let lines = try String(contentsOfFile: accounts, encoding: .utf8).split(separator: "\n")
            let people = lines.compactMap { line -> Account? in
                let parts = line.split(separator: " ").map(String.init)
                guard parts.count == 3, parts[0].contains("@") else { return nil }
                let json = Data(#"{"token":"\#(parts[2])","user_id":"\#(parts[1])"}"#.utf8)
                guard let session = try? JSONDecoder().decode(DevAuth.Session.self, from: json) else { return nil }
                return Account(email: parts[0], session: session)
            }
            guard people.count >= count else { throw ValidationError("\(accounts) has \(people.count) people, the steps need \(count)") }
            return Array(people.prefix(count))
        }
        let tag = UUIDv7.generate().suffix(6)
        var people: [Account] = []
        for i in 0..<count {
            let email = "load-\(tag)-\(i)@loadtest.wxnderlist.invalid"
            people.append(Account(email: email, session: try await DevAuth.signIn(baseURL: server, email: email, name: "Load \(i)")))
        }
        return people
    }
}

/// One simulated person's app.
final class Person: @unchecked Sendable {
    let index: Int
    let account: Account
    let store: Store
    let transport: SocketTransport
    let engine: SyncEngine
    let coordinator: SyncCoordinator
    let stats: Stats

    init(index: Int, account: Account, server: URL, stats: Stats) throws {
        self.index = index
        self.account = account
        self.stats = stats
        store = try Store()
        // Its own URLSession per 10 people: one session's delegate queue handles every frame of its
        // sockets, and a thousand people on URLSession.shared timed out on this side (the server was idle).
        transport = SocketTransport(baseURL: server, token: account.session.token, userID: account.session.userID,
                                    connector: Person.connector(for: index))
        engine = try SyncEngine(store: store, transport: transport, userID: account.session.userID)
        coordinator = SyncCoordinator(engine: engine, transport: transport, watchNetwork: false)
    }

    static let sessions: [URLSession] = (0..<100).map { _ in
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpMaximumConnectionsPerHost = 64  // each socket holds a connection (the default is 6)
        return URLSession(configuration: configuration)
    }
    static func session(for index: Int) -> URLSession { sessions[(index / 10) % sessions.count] }

    /// URLSession's WebSocket on the Mac (spread over the sessions); on Linux the platform's
    /// own (SwiftNIO's: its event loops are shared already).
    static func connector(for index: Int) -> WebSocketConnector {
        #if canImport(Darwin)
        URLSessionWebSocketConnector(session: session(for: index))
        #else
        defaultWebSocketConnector()
        #endif
    }

    func open() async throws {
        let stats = stats, index = index
        await coordinator.onStatus { status in
            if case .limited(let message) = status { stats.note(limited: message, by: index) }
        }
        // The error itself, not the status's plain words: what went wrong is the point here.
        await coordinator.onFailure { error in stats.note(failed: String(describing: error), by: index) }
        let started = Date()
        await coordinator.start()
        // A refused connection (a full proxy's 502) is tried again, as the app's own backoff would,
        // instead of ending everyone's step.
        for attempt in 1...5 {
            do { try await coordinator.syncAndWait(); break } catch {
                if attempt == 5 { throw error }
                stats.count("open retried")
                try await _Concurrency.Task.sleep(for: .seconds(Double(attempt) * 2 + Double.random(in: 0...3)))
            }
        }
        stats.add("first_sync", Date().timeIntervalSince(started))
    }

    func close() async { await coordinator.stop() }
}

/// What a step measured. Shared by every person's tasks.
final class Stats: @unchecked Sendable {
    private let lock = NSLock()
    private var samples: [String: [Double]] = [:]
    private var failures: [String: Int] = [:]
    private var limits: [String: Int] = [:]
    private var counts: [String: Int] = [:]
    private var phase = "start"

    /// The phase under way: each failure is counted with it ("closed (close)" is the tool shutting
    /// apps down mid-walk, not a socket lost during the run).
    func enter(_ name: String) { lock.withLock { phase = name } }
    var currentPhase: String { lock.withLock { phase } }

    func add(_ name: String, _ seconds: Double) { lock.withLock { samples[name, default: []].append(seconds) } }
    func count(_ name: String) { lock.withLock { counts[name, default: 0] += 1 } }
    func note(failed message: String, by person: Int) {
        // One kind of failure, whatever its reference (the server gives each 500 its own).
        let kind = message.replacingOccurrences(of: #","ref":"[a-z0-9]+""#, with: "", options: .regularExpression)
        lock.withLock { failures["\(kind) (\(phase))", default: 0] += 1 }
    }
    func note(limited message: String, by person: Int) { lock.withLock { limits[message, default: 0] += 1 } }

    var snapshot: (samples: [String: [Double]], failures: [String: Int], limits: [String: Int], counts: [String: Int]) {
        lock.withLock { (samples, failures, limits, counts) }
    }
}

/// A new to-do whose arrival everyone else's store is watched for.
struct Watched {
    let taskID: String
    let author: Int
    let made: Date
    var acked = false
    var seenBy: Set<Int>
    /// Who should see it: the people in its folder.
    let audience: [Int]
}

final class Watch: @unchecked Sendable {
    private let lock = NSLock()
    private var open: [Watched] = []
    func add(_ w: Watched) { lock.withLock { open.append(w) } }
    func take() -> [Watched] { lock.withLock { let all = open; open = []; return all } }
    func putBack(_ ws: [Watched]) { lock.withLock { open.append(contentsOf: ws) } }
    var isEmpty: Bool { lock.withLock { open.isEmpty } }
}

struct StepResult {
    let people: Int
    let json: [String: Any]
    let summary: String
    let ok: Bool
}

struct LoadStep {
    let server: URL
    let people: [Account]
    let seconds: Int
    let pace: Double
    /// Percent of people who only watch: every person whose index falls in it (spread evenly) never acts.
    var idle = 0
    var settleSpread = 10.0
    let lists: Int
    let groupSize: Int
    let bigGroup: Int
    let verifyAtOnce: Int
    let rampUp: Double
    let seed: UInt64

    /// How long a new to-do may take to reach everyone before it counts as late.
    static let lateAfter = 30.0

    func run() async -> StepResult {
        let pace = pace, idle = idle, settleSpread = settleSpread, seed = seed, rampUp = rampUp, lists = lists, server = server
        let stats = Stats()
        let watch = Watch()
        var apps: [Person] = []
        var problems: [String] = []
        var phases: [String: Double] = [:]
        var folders: [(owner: Person, id: String)] = []
        let n = people.count
        func timed<T>(_ name: String, _ body: () async throws -> T) async rethrows -> T {
            let started = Date()
            stats.enter(name)
            defer { phases[name] = Date().timeIntervalSince(started) }
            return try await body()
        }

        do {
            // Everyone opens the app, spread over the ramp-up (people don't all open it at once).
            apps = try people.enumerated().map { try Person(index: $0.offset, account: $0.element, server: server, stats: stats) }
            try await timed("open") {
                try await withThrowingTaskGroup(of: Void.self) { group in
                    for app in apps {
                        let delay = n > 1 ? rampUp * Double(app.index) / Double(n - 1) : 0
                        group.addTask {
                            try await _Concurrency.Task.sleep(for: .milliseconds(Int(delay * 1000)))
                            try await app.open()
                        }
                    }
                    try await group.waitForAll()
                }
            }

            // The groups: everyone in one folder, or folders of `groupSize` (the first `bigGroup` in one bigger one).
            let groups = Self.groups(apps, size: groupSize, big: bigGroup)
            let made = try await timed("share") { () async throws -> [(Int, String)] in
                // Ten groups at a time: setting up 200 at once is ~600 invitations and acceptances in a
                // few seconds (each acceptance makes every member walk), not the everyday load measured here.
                var made: [(Int, String)] = []
                let numbered = Array(groups.enumerated())
                for start in stride(from: 0, to: numbered.count, by: 10) {
                    made += try await withThrowingTaskGroup(of: (Int, String).self) { group in
                        for (g, members) in numbered[start..<min(start + 10, numbered.count)] {
                            group.addTask { (g, try await Self.share(members, lists: lists, title: "Load \(n) \(seed) \(g + 1)")) }
                        }
                        return try await group.reduce(into: []) { $0.append($1) }
                    }
                }
                return made
            }
            var folderOf: [Int: String] = [:]
            var audienceOf: [Int: [Int]] = [:]
            for (g, id) in made.sorted(by: { $0.0 < $1.0 }) {
                folders.append((groups[g][0], id))
                for app in groups[g] {
                    folderOf[app.index] = id
                    audienceOf[app.index] = groups[g].map(\.index)
                }
            }

            // Everyone has their folder's lists before the clock starts.
            try await timed("joined") {
                for app in apps {
                    var tries = 0
                    while try app.store.lists().filter({ $0.sharedFolderID == folderOf[app.index] }).count < lists {
                        tries += 1
                        if tries > 20 { throw LoadError.missing("person \(app.index) never got the folder's lists") }
                        try await app.coordinator.syncAndWait()
                    }
                }
            }

            // Activity: each person acts every `pace` seconds on average.
            let deadline = Date().addingTimeInterval(Double(seconds))
            let everyone = apps, folderOfPerson = folderOf, audiences = audienceOf
            let end = deadline.addingTimeInterval(LoadStep.lateAfter)
            let watcher = _Concurrency.Task { await LoadStep.watch(watch, apps: everyone, stats: stats, until: end) }
            for app in everyone { _ = await app.engine.takeLiveCounts() }  // setup (sharing, joining) walks; count activity only
            print("  activity starts: \(n) people, \(seconds)s")
            await timed("activity") {
                await withTaskGroup(of: Void.self) { group in
                    for app in everyone where !LoadStep.isIdle(app.index, percent: idle) {
                        let personSeed = seed &+ UInt64(app.index) &* 7919
                        let folder = folderOfPerson[app.index] ?? "", audience = audiences[app.index] ?? [app.index]
                        group.addTask {
                            await LoadStep.act(app, folderID: folder, audience: audience, until: deadline, pace: pace, seed: personSeed, stats: stats, watch: watch)
                        }
                    }
                }
            }
            await watcher.value
            print("  activity ends")

            // Settle: everyone syncs until nothing is pending, then once more, then every store is checked.
            try await timed("settle") {
                for round in 0..<10 {
                    try await withThrowingTaskGroup(of: Void.self) { group in
                        for app in apps {
                            group.addTask {
                                // The first round spread over `settleSpread` seconds, as a deploy's
                                // reconnects are (SyncCoordinator's 0-10 s): not every app in the same instant.
                                if round == 0, settleSpread > 0 { try await Task.sleep(for: .milliseconds(Int.random(in: 0...Int(settleSpread * 1000)))) }
                                try await app.coordinator.syncAndWait()
                            }
                        }
                        try await group.waitForAll()
                    }
                    if try !apps.contains(where: { try $0.store.hasPending() }) { break }
                }
                try await withThrowingTaskGroup(of: Void.self) { group in
                    for app in apps { group.addTask { try await app.coordinator.syncAndWait() } }
                    try await group.waitForAll()
                }
            }

            // Live updates in the activity (and its settling): applied on their own, or needing a walk.
            for app in apps {
                let counts = await app.engine.takeLiveCounts()
                for _ in 0..<counts.applied { stats.count("live_applied") }
                for _ in 0..<counts.walked { stats.count("live_walked") }
                for (reason, n) in counts.reasons { for _ in 0..<n { stats.count("walk: \(reason)") } }
            }
            let verifyAtOnce = verifyAtOnce
            problems += try await timed("verify") { try await Self.verify(apps, server: server, atOnce: verifyAtOnce) }
        } catch {
            // Printed now: a run stopped from outside never reaches the report.
            print("  error in \(stats.currentPhase): \(error)")
            problems.append("error: \(error)")
        }

        // Each folder's owner deletes it; then everyone closes the app.
        if !folders.isEmpty {
            let all = folders, deleteAtOnce = 16
            let failures = await timed("delete") { () async -> [String] in
                // A few at a time: cleanup, not load (each deletes a whole folder of lists and to-dos).
                await withTaskGroup(of: String?.self) { group in
                    var started = 0, failed: [String] = []
                    for (owner, id) in all {
                        if started >= deleteAtOnce, let f = await group.next() { if let f { failed.append(f) } }
                        started += 1
                        group.addTask {
                            do {
                                try await owner.engine.deleteSharedFolder(id)
                                try await owner.coordinator.syncAndWait()
                                return nil
                            } catch { return "deleting a folder: \(error)" }
                        }
                    }
                    return await group.reduce(into: failed) { if let f = $1 { $0.append(f) } }
                }
            }
            problems += failures
        }
        stats.enter("close")
        for app in apps { await app.close() }
        return Self.result(people: n, stats: stats, phases: phases, problems: problems, seconds: seconds)
    }

    /// Splits people into folders: all in one (size 0), or of `size`, the first `big` in one bigger one.
    static func groups(_ apps: [Person], size: Int, big: Int) -> [[Person]] {
        guard size > 0 else { return [apps] }
        var groups: [[Person]] = []
        var rest = apps[...]
        if big > 0 {
            groups.append(Array(rest.prefix(big)))
            rest = rest.dropFirst(big)
        }
        while !rest.isEmpty {
            groups.append(Array(rest.prefix(size)))
            rest = rest.dropFirst(size)
        }
        return groups
    }

    /// One shared folder: the first person makes it with its lists, invites a few admins, and they invite the rest.
    static func share(_ members: [Person], lists: Int, title: String) async throws -> String {
        let owner = members[0]
        let folder = try await owner.engine.createSharedFolder(title: title)
        for l in 0..<lists { try await owner.engine.createList(title: "List \(l + 1)", inSharedFolder: folder.id) }
        try await owner.coordinator.syncAndWait()
        let rest = Array(members.dropFirst())
        let admins = Array(rest.prefix(Int(Double(rest.count).squareRoot().rounded(.up))))
        for admin in admins {
            try await owner.engine.inviteToFolder(email: admin.account.email, folderID: folder.id, role: "admin")
        }
        try await acceptAll(admins, folderID: folder.id)
        let others = Array(rest.dropFirst(admins.count))
        try await withThrowingTaskGroup(of: Void.self) { group in
            for (a, admin) in admins.enumerated() {
                let mine = others.enumerated().filter { $0.offset % admins.count == a }.map(\.element)
                group.addTask {
                    for person in mine { try await admin.engine.inviteToFolder(email: person.account.email, folderID: folder.id) }
                }
            }
            try await group.waitForAll()
        }
        // People accept over time, not all in one second: ten at a time, a second apart.
        // (100 at once overloads the server: every acceptance makes every member walk.)
        for start in stride(from: 0, to: others.count, by: 10) {
            try await acceptAll(Array(others[start..<min(start + 10, others.count)]), folderID: folder.id)
            try await _Concurrency.Task.sleep(for: .seconds(1))
        }
        return folder.id
    }

    static func acceptAll(_ apps: [Person], folderID: String) async throws {
        try await withThrowingTaskGroup(of: Void.self) { group in
            for app in apps {
                group.addTask {
                    for _ in 0..<20 {
                        try await app.coordinator.syncAndWait()
                        let invites = try app.store.myFolderMemberships().filter { $0.sharedFolderID == folderID }
                        if invites.contains(where: \.isAccepted) { return }
                        if let invite = invites.first {
                            try await app.engine.acceptFolderInvite(membershipID: invite.id)
                            try await app.coordinator.syncAndWait()
                            return
                        }
                        try await _Concurrency.Task.sleep(for: .milliseconds(500))
                    }
                    throw LoadError.missing("person \(app.index) never got the invitation")
                }
            }
            try await group.waitForAll()
        }
    }

    /// One person: wait a while, do something in the folder, as a person would.
    /// Idle people spread evenly through the indexes (so each folder gets its share): 30% idles 30 of every 100.
    static func isIdle(_ index: Int, percent: Int) -> Bool { (index * 37) % 100 < percent }

    static func act(_ app: Person, folderID: String, audience: [Int], until deadline: Date, pace: Double, seed: UInt64, stats: Stats, watch: Watch) async {
        var rng = SeededRandom(seed: seed)
        var made = 0
        // The first action comes anywhere in the first pace, so people don't act in step.
        var wait = Double.random(in: 0..<pace, using: &rng)
        while Date().addingTimeInterval(wait) < deadline {
            try? await _Concurrency.Task.sleep(for: .milliseconds(Int(wait * 1000)))
            wait = -pace * log(1 - Double.random(in: 0..<1, using: &rng))
            do {
                let lists = try app.store.lists().filter { $0.sharedFolderID == folderID }
                guard let list = lists.randomElement(using: &rng) else { continue }
                let tasks = try app.store.tasks(inList: list.id)
                let roll = Int.random(in: 0..<100, using: &rng)
                if roll < 35 || tasks.isEmpty {
                    made += 1
                    let task = try await app.engine.createTask(listID: list.id, title: "p\(app.index) #\(made)")
                    watch.add(Watched(taskID: task.id, author: app.index, made: Date(), seenBy: [app.index], audience: audience))
                    stats.count("add")
                } else if let task = tasks.randomElement(using: &rng) {
                    switch roll {
                    case 35..<55:
                        try await app.engine.completeTask(task.id, !task.completed)
                        stats.count("complete")
                    case 55..<70:
                        try await app.engine.updateTask(task.id) { $0.title = "p\(app.index) renamed" }
                        stats.count("rename")
                    case 70..<80:
                        try await app.engine.updateTask(task.id) { $0.starred.toggle() }
                        stats.count("star")
                    default:
                        _ = try await app.engine.addComment(to: task.id, text: "from p\(app.index)")
                        stats.count("comment")
                    }
                }
                await app.coordinator.nudge()
            } catch {
                stats.note(failed: "local edit: \(error)", by: app.index)
            }
        }
    }

    /// Watches every new to-do arrive in everyone's store (and leave its author's pending).
    static func watch(_ watch: Watch, apps: [Person], stats: Stats, until end: Date) async {
        while true {
            let now = Date()
            var still: [Watched] = []
            for var w in watch.take() {
                let age = now.timeIntervalSince(w.made)
                if !w.acked, let pending = try? apps[w.author].store.allPending(), !pending.contains(where: { $0.id == w.taskID }) {
                    w.acked = true
                    stats.add("acked", age)
                }
                for index in w.audience where !w.seenBy.contains(index) {
                    if (try? apps[index].store.fetch(TaskRecord.self, id: w.taskID)) != nil {
                        w.seenBy.insert(index)
                        stats.add("seen", age)
                    }
                }
                if w.acked && w.seenBy.count == w.audience.count { continue }
                if age > lateAfter {
                    stats.count("late")
                    for _ in 0..<(w.audience.count - w.seenBy.count) { stats.count("late_people") }
                    continue
                }
                still.append(w)
            }
            watch.putBack(still)
            if now > end && watch.isEmpty { return }
            try? await _Concurrency.Task.sleep(for: .milliseconds(50))
        }
    }

    /// Every store against what the server says that person can see, `atOnce` at a time.
    static func verify(_ apps: [Person], server: URL, atOnce: Int) async throws -> [String] {
        var checker = Harness(server: server, seed: 0, users: 0, devicesPerUser: 0, live: false, verbose: false)
        checker.accounts = apps.map(\.account)
        let harness = checker
        var problems: [String] = []
        for start in stride(from: 0, to: apps.count, by: max(1, atOnce)) {
            let batch = Array(apps[start..<min(start + max(1, atOnce), apps.count)])
            problems += try await withThrowingTaskGroup(of: [String].self) { group in
                for app in batch {
                    group.addTask {
                        var found: [String] = []
                        if try app.store.hasPending() { found.append("p\(app.index) still has pending changes") }
                        let truth = try await harness.serverSnapshot(for: app.account)
                        let local = try app.store.snapshot()
                        let differing = Set(truth.keys).union(local.keys).filter { truth[$0] != local[$0] }
                        for key in differing.sorted().prefix(5) {
                            found.append("p\(app.index) \(key): " + Self.difference(truth[key], local[key]))
                        }
                        if differing.count > 5 { found.append("p\(app.index): \(differing.count - 5) more differ") }
                        return found
                    }
                }
                return try await group.reduce(into: []) { $0 += $1 }
            }
        }
        return problems
    }

    /// The fields that differ (or which side is missing).
    static func difference(_ server: JSONValue?, _ local: JSONValue?) -> String {
        guard let server else { return "missing on the server" }
        guard let local else { return "missing here" }
        guard case .object(let a) = server, case .object(let b) = local else { return "server \(server) / local \(local)" }
        return Set(a.keys).union(b.keys).sorted().filter { a[$0] != b[$0] }
            .map { "\($0): server \(a[$0]?.description ?? "none") / local \(b[$0]?.description ?? "none")" }.joined(separator: "; ")
    }

    static func percentile(_ values: [Double], _ p: Double) -> Double? {
        guard !values.isEmpty else { return nil }
        let sorted = values.sorted()
        return sorted[min(sorted.count - 1, Int((p * Double(sorted.count)).rounded(.up)) - 1 < 0 ? 0 : Int((p * Double(sorted.count)).rounded(.up)) - 1)]
    }

    static func result(people: Int, stats: Stats, phases: [String: Double], problems: [String], seconds: Int) -> StepResult {
        let s = stats.snapshot
        var json: [String: Any] = ["people": people, "seconds": seconds, "problems": problems,
                                   "failures": s.failures, "limited": s.limits, "counts": s.counts,
                                   "phases": phases.mapValues { (($0 * 10).rounded() / 10) }]
        var lines = ["", "== \(people) \(people == 1 ? "person" : "people") =="]
        func ms(_ v: Double?) -> String { v.map { "\(Int(($0 * 1000).rounded()))ms" } ?? "-" }
        for name in ["first_sync", "acked", "seen"] {
            let values = s.samples[name] ?? []
            let stat: [String: Any] = ["n": values.count, "p50": percentile(values, 0.5) ?? 0, "p95": percentile(values, 0.95) ?? 0,
                                       "p99": percentile(values, 0.99) ?? 0, "max": values.max() ?? 0]
            json[name] = stat
            lines.append("  \(name.padding(toLength: 10, withPad: " ", startingAt: 0)) n=\(values.count) p50 \(ms(percentile(values, 0.5))) p95 \(ms(percentile(values, 0.95))) p99 \(ms(percentile(values, 0.99))) max \(ms(values.max()))")
        }
        let actions = ["add", "complete", "rename", "star", "comment"].map { "\($0) \(s.counts[$0] ?? 0)" }.joined(separator: ", ")
        lines.append("  actions    \(actions)")
        lines.append("  phases     " + ["open", "share", "joined", "activity", "settle", "verify", "delete"].compactMap { k in phases[k].map { "\(k) \(String(format: "%.1f", $0))s" } }.joined(separator: ", "))
        let late = s.counts["late"] ?? 0
        let applied = s.counts["live_applied"] ?? 0, walked = s.counts["live_walked"] ?? 0
        lines.append("  live       \(applied) applied, \(walked) walked" + (applied + walked > 0 ? " (\(100 * applied / (applied + walked))% without a walk)" : ""))
        for (reason, n) in s.counts.filter({ $0.key.hasPrefix("walk: ") }).sorted(by: { $0.value > $1.value }).prefix(6) {
            lines.append("    \(n)× \(reason.dropFirst(6))")
        }
        lines.append("  late       \(late) to-dos (\(s.counts["late_people"] ?? 0) people waited over \(Int(lateAfter))s)")
        // Syncs cut off when the tool shuts the apps down at the end aren't failures of the run.
        let (atClose, during) = (s.failures.filter { $0.key.hasSuffix("(close)") }, s.failures.filter { !$0.key.hasSuffix("(close)") })
        lines.append("  failed     \(during.values.reduce(0, +))" + during.sorted { $0.value > $1.value }.prefix(5).map { "\n    \($0.value)× \($0.key.prefix(200))" }.joined())
        if !atClose.isEmpty { lines.append("  cut off    \(atClose.values.reduce(0, +)) syncs under way when the apps were shut down at the end (not failures)") }
        lines.append("  limited    \(s.limits.values.reduce(0, +))" + s.limits.map { "\n    \($0.value)× \($0.key.prefix(200))" }.joined())
        lines.append("  converged  \(problems.isEmpty ? "yes" : "NO (\(problems.count) problems)")" + problems.prefix(15).map { "\n    \($0)" }.joined())
        return StepResult(people: people, json: json, summary: lines.joined(separator: "\n"), ok: problems.isEmpty && late == 0)
    }
}

enum LoadError: Error, CustomStringConvertible {
    case missing(String)
    var description: String {
        switch self { case .missing(let what): return what }
    }
}
