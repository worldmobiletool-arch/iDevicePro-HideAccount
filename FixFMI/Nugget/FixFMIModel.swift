// ============================================================
// iDevicePro TEAM
// DEVELOPER: SHERZOD99
// ============================================================

import Foundation
import SwiftUI
import UIKit

/// The screen's state: the device identity, the registration, the log, and the
/// one action.
///
/// There is no connection step.  The container manager resolves the Find My
/// container from inside the app, so nothing here waits for a tunnel, a pairing
/// record or a VPN - the run either reaches the container or it does not, and
/// the log says which.
///
/// The registration check runs on appear and again on demand.  It is what
/// decides whether the button does anything: an unregistered device must not
/// start a run, because the run would change a system file on a device the panel
/// has not authorised.
///
/// The licence key is the device's **real identifier** - its UDID, or its serial
/// as the fallback - not a UUID this app invents.  The panel answers
/// UNAUTHORIZED for any identifier it has never seen, so a generated UUID could
/// never license a device.  See `DeviceIdentity`.
@MainActor
final class FixFMIModel: ObservableObject {

    // MARK: - Published

    @Published private(set) var model = ""
    @Published private(set) var productType = ""
    @Published private(set) var iosVersion = ""
    @Published private(set) var identifier = ""
    @Published private(set) var registration: DeviceRegistration.Result?
    @Published private(set) var checking = false
    @Published private(set) var log: [String] = []
    @Published private(set) var busy = false
    @Published var notice: String?

    /// Whether the button may start a run.
    var canRun: Bool {
        !busy && !checking && (registration?.isAuthorized ?? false)
    }

    // MARK: - Refresh

    /// Read the device identity and check the registration.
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

        await checkRegistration()
    }

    /// Ask the panel about this device.
    func checkRegistration() async {
        guard !checking else { return }
        checking = true
        defer { checking = false }

        guard !identifier.isEmpty else {
            registration = .unauthorized
            append("No device identifier: the panel cannot license this device.")
            return
        }

        append("Checking registration status\u{2026}")
        let result = await DeviceRegistration.check(identifier: identifier)
        registration = result
        append(result.message)
        if case .unauthorized = result {
            append("Register the UUID \(identifier) on \(DeviceRegistration.website)")
        }
    }

    // MARK: - Run

    /// The whole job: clear the state file.
    func run() async {
        guard !busy else { return }
        guard let registration, registration.isAuthorized else {
            notice = registration?.notice ?? "Check the registration first."
            return
        }

        busy = true
        notice = nil
        log.removeAll()
        defer { busy = false }

        append("Starting\u{2026}")
        do {
            // Same reason as the identifier read: the container query, the plist
            // round-trip and the write are all blocking, and on the main actor
            // they would freeze the log the operator is watching.
            let lines = LineCollector()
            let outcome = try await Task.detached(priority: .userInitiated) {
                try FindMyFix.run { line in lines.append(line) }
            }.value
            lines.drain(into: self)

            let keys = outcome.existingKeys.map { "\($0)" } ?? "none readable"
            append("Hide Account Successfully! (\(keys) key(s) preserved)")
            notice = "Done.\nThe device's Find My state is cleared. "
                + "Reboot the device, then run the restore."
        } catch {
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
