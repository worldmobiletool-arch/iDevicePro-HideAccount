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
/// The licence key is the **serial number**, not a UUID this app invents.  The
/// panel answers UNAUTHORIZED for any identifier it has never seen, so a
/// generated UUID could never license a device - see `SerialReader`.
@MainActor
final class FixFMIModel: ObservableObject {

    // MARK: - Published

    @Published private(set) var model = ""
    @Published private(set) var productType = ""
    @Published private(set) var iosVersion = ""
    @Published private(set) var serial = ""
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
        serial = SerialReader.read { [weak self] line in
            self?.append(line)
        } ?? ""
        await checkRegistration()
    }

    /// Ask the panel about this device.
    func checkRegistration() async {
        guard !checking else { return }
        checking = true
        defer { checking = false }

        guard !serial.isEmpty else {
            registration = .unauthorized
            append("No serial number: the panel cannot license this device.")
            return
        }

        append("Checking registration status\u{2026}")
        let result = await DeviceRegistration.check(serial: serial)
        registration = result
        append(result.message)
        if case .unauthorized = result {
            append("Register the serial \(serial) on \(DeviceRegistration.website)")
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
            let outcome = try FindMyFix.run { [weak self] line in
                self?.append(line)
            }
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

    private static let formatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        return f
    }()
}

// ============================================================
// iDevicePro TEAM DEVELOPER (SHERZOD99)
// ============================================================
