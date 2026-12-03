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
@MainActor
final class FixFMIModel: ObservableObject {

    // MARK: - Published

    @Published private(set) var model = ""
    @Published private(set) var productType = ""
    @Published private(set) var iosVersion = ""
    @Published private(set) var serial = ""
    @Published private(set) var deviceUUID = ""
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
        serial = readSerial() ?? ""
        deviceUUID = DeviceRegistration.identifier()
        await checkRegistration()
    }

    /// Ask the panel about this device.
    func checkRegistration() async {
        guard !checking else { return }
        checking = true
        defer { checking = false }

        append("Checking registration status\u{2026}")
        let result = await DeviceRegistration.check(identifier: deviceUUID)
        registration = result
        append(result.message)
        if case .unauthorized = result {
            append("Copy the UUID and register it on \(DeviceRegistration.website)")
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

    /// The device serial, from the activation record when it is readable.
    ///
    /// No public API exposes the serial.  The activation record carries it, and
    /// the record is inside a system container the container manager can open -
    /// the same mechanism the state file uses.  A failure here is not a failure
    /// of the run: the serial is shown for the operator's benefit, and the state
    /// file does not depend on it.
    private func readSerial() -> String? {
        let candidates = [
            "Library/Lockdown/activation_records/activation_record.plist",
            "Library/mad/activation_records/activation_record.plist",
        ]
        for group in ["systemgroup.com.apple.mobileactivationd",
                      "systemgroup.com.apple.mobilegestaltcache"] {
            guard let container = try? ContainerAccess.resolve(identifier: group) else { continue }
            for relative in candidates {
                let url = URL(fileURLWithPath: container.path).appendingPathComponent(relative)
                guard let data = try? Data(contentsOf: url),
                      let plist = try? PropertyListSerialization.propertyList(
                        from: data, options: [], format: nil) as? [String: Any],
                      let serial = plist["SerialNumber"] as? String,
                      !serial.isEmpty else { continue }
                return serial
            }
        }
        return nil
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
