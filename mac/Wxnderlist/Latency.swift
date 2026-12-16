import Foundation

/// How long an edit takes to show (only with WX_LATENCY_FILE set: mac-check
/// fails if redraws after a change get slow again). One line per measurement.
enum Latency {
    nonisolated(unsafe) static var started: [String: Date] = [:]
    #if DEBUG
    static let file = Checks.env["WX_LATENCY_FILE"]
    #else
    static let file: String? = nil
    #endif

    static func start(_ name: String) { if file != nil { started[name] = Date() } }

    static func end(_ name: String) {
        guard let file, let t = started.removeValue(forKey: name) else { return }
        let line = "\(name) \(Int(Date().timeIntervalSince(t) * 1000))\n"
        if let h = FileHandle(forWritingAtPath: file) { h.seekToEndOfFile(); h.write(Data(line.utf8)); h.closeFile() }
        else { FileManager.default.createFile(atPath: file, contents: Data(line.utf8)) }
    }
}
