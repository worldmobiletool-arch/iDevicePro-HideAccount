// ============================================================
// iDevicePro TEAM
// DEVELOPER: SHERZOD99
// ============================================================

import Foundation
import SwiftUI
import UIKit

/// The screen's state: the device identity, the log, and the one action.
///
/// ## No registration step
///
/// There is no licence check and no connection step.  The Start button is live
/// as soon as the screen appears: the container manager resolves the Find My
/// container from inside the app, so the run either reaches it or it does not,
/// and the log says which.
///
/// The identifier is still read and shown, because an operator needs to know
/// which device they are about to change.
@MainActor
final class FixFMIModel: ObservableObject {

    // MARK: - Published

    @Published private(set) var model = ""
    @Published private(set) var productType = ""
    @Published private(set) var iosVersion = ""
    @Published private(set) var identifier = ""
    @Published private(set) var log: [String] = []
    @Published private(set) var busy = false
    @Published var notice: String?

    /// Whether the button may start a run.
    ///
    /// Only "not already running": there is nothing to wait for.
    var canRun: Bool { !busy }

    // MARK: - Refresh

    /// Read the device identity.
    func refresh() async {
        guard !busy else { return }
        let device = UIDevice.current
        model = device.model
        productType = hardwareIdentifier()
        iosVersion = device.systemVersion

        // The read touches the container manager and the filesystem, so it runs
        // off the main actor: a blocking call here would freeze the screen
        // before the first frame is drawn.
        let lines = LineCollector()
        let read = await Task.detached(priority: .userInitiated) {
            DeviceIdentity.read { line in lines.append(line) }
        }.value
        lines.drain(into: self)
        identifier = read ?? ""
    }

    // MARK: - Run

    /// The whole job: clear the state file.
    func run() async {
        guard !busy else { return }

        busy = true
        notice = nil
        log.removeAll()
        defer { busy = false }

        append("Starting\u{2026}")

        // Same reason as the identifier read: the container query, the plist
        // round-trip and the write are all blocking, and on the main actor they
        // would freeze the log the operator is watching.
        let lines = LineCollector()
        do {
            let outcome = try await Task.detached(priority: .userInitiated) {
                try FindMyFix.run { line in lines.append(line) }
            }.value
            lines.drain(into: self)

            let keys = outcome.existingKeys.map { "\($0)" } ?? "none readable"
            append("Hide Account Successfully! (\(keys) key(s) preserved)")
            notice = "Done.\nThe device's Find My state is cleared. "
                + "Reboot the device, then run the restore."
        } catch {
            // Drain first: the work logs every step it tried, and those lines
            // are the only record of why it failed.  Draining after the throw
            // would lose them - measured, an earlier build showed one error line
            // and none of the four strategy attempts.
            lines.drain(into: self)
            let detail = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            append(errorLine(detail))
            notice = errorNotice(detail)
        }
    }

    /// The failure line and notice.
    ///
    /// Functions rather than literals at the call site: a string that only ever
    /// reaches a log call is a value the optimiser folds away, and a folded-away
    /// failure line is the one line the operator needs.
    @inline(never)
    @_optimize(none)
    private func errorLine(_ detail: String) -> String { "Hide Account Error! \(detail)" }

    @inline(never)
    @_optimize(none)
    private func errorNotice(_ detail: String) -> String { "Hide Account Error!\n\(detail)" }

    // MARK: - Identity

    /// The hardware identifier, e.g. `iPhone14,3`.
    ///
    /// `uname` reports it in `machine`; `UIDevice.model` only says "iPhone".
    private func hardwareIdentifier() -> String {
        var info = utsname()
        guard uname(&info) == 0 else { return UIDevice.current.model }
        let mirror = Mirror(reflecting: info.machine)
        let bytes = mirror.children.compactMap { $0.value as? Int8 }
        let text = bytes.map { Character(UnicodeScalar(UInt8(bitPattern: $0))) }
        let value = String(text).trimmingCharacters(in: CharacterSet(charactersIn: "\0"))
        return value.isEmpty ? UIDevice.current.model : value
    }

    // MARK: - Log

    private func append(_ line: String) {
        let stamp = Self.formatter.string(from: Date())
        log.append("[\(stamp)] \(line)")
    }

    /// The same, for a line produced off the main actor.
    ///
    /// `LineCollector` calls this from the main actor once the work returns, so
    /// the published array is only ever touched here.
    func appendFromWorker(_ line: String) {
        append(line)
    }

    private static let formatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        return f
    }()
}

/// A thread-safe buffer for log lines produced off the main actor.
///
/// The work runs in a detached task, so its log callback cannot touch the
/// published `log` array directly - that would be a data race.  Lines land here
/// instead, and the main actor drains them once the work returns.
///
/// A lock rather than an actor on purpose: the callback is synchronous and
/// called from inside the blocking work, so it cannot `await`.
final class LineCollector: @unchecked Sendable {

    private let lock = NSLock()
    private var lines: [String] = []

    func append(_ line: String) {
        lock.lock()
        defer { lock.unlock() }
        lines.append(line)
    }

    /// Hand every buffered line to `model` and empty the buffer.
    @MainActor
    func drain(into model: FixFMIModel) {
        lock.lock()
        let pending = lines
        lines.removeAll()
        lock.unlock()
        for line in pending {
            model.appendFromWorker(line)
        }
    }
}

// ============================================================
// iDevicePro TEAM DEVELOPER (SHERZOD99)
// ============================================================
