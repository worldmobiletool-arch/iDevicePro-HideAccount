// ============================================================
// iDevicePro TEAM
// DEVELOPER: SHERZOD99
// ============================================================

import Foundation

/// The app's log sink.
///
/// The main app's version rotates a file, mirrors to the console and keeps a
/// ring buffer for the diagnostics block.  This app has one screen with a log
/// list on it, so the sink is the list: `write` appends to a buffer the view
/// reads, and `writeDetail` is the same thing under the name the AirTraffic
/// library calls it by.
///
/// It is a singleton because the library's log callback is a C function pointer
/// with no context to carry a reference through.
final class AppLog: @unchecked Sendable {
    static let shared = AppLog()

    private let lock = NSLock()
    private var lines: [String] = []
    private var handler: ((String) -> Void)?

    private init() {}

    /// Called by the view to receive lines as they arrive.
    func setHandler(_ handler: ((String) -> Void)?) {
        lock.lock()
        self.handler = handler
        lock.unlock()
    }

    /// Append one line.
    static func write(_ line: String) {
        shared.append(line)
    }

    /// Append one line from a library that names its sink differently.
    static func writeDetail(_ line: String, family: String) {
        shared.append(line)
    }

    /// Everything written so far, oldest first.
    static func snapshot() -> [String] {
        shared.lock.lock()
        defer { shared.lock.unlock() }
        return shared.lines
    }

    /// Drop the buffer, for a run that starts fresh.
    static func reset() {
        shared.lock.lock()
        shared.lines.removeAll()
        shared.lock.unlock()
    }

    private func append(_ line: String) {
        lock.lock()
        lines.append(line)
        let handler = self.handler
        lock.unlock()
        handler?(line)
    }
}

// ============================================================
// iDevicePro TEAM DEVELOPER (SHERZOD99)
// ============================================================
