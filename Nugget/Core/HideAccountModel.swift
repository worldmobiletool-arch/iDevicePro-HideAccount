// ============================================================
// iDevicePro TEAM
// DEVELOPER: SHERZOD99
// ============================================================

import Foundation
import SwiftUI
import Minimuxer

/// Drives the Hide Account screen.
///
/// The run log is user-facing, so it says what is happening and never how: no
/// paths, no key names, no service names. A reader of the log learns the state
/// of their own run and nothing about the licensing path.
@MainActor
final class HideAccountModel: ObservableObject {

    // MARK: - Published state

    @Published private(set) var deviceModel = ""
    @Published private(set) var productType = ""
    @Published private(set) var iosVersion = ""
    @Published private(set) var serial = ""
    @Published private(set) var log: [String] = []
    @Published private(set) var busy = false
    @Published var notice: String?

    // MARK: - Private

    private var didRefresh = false
    private var connected = false

    // MARK: - Device identity

    /// Reads model / product type / iOS version / serial from the device.
    func refreshDevice() async {
        guard !didRefresh else { return }
        didRefresh = true

        let device = UIDevice.current
        deviceModel = device.model
        iosVersion = device.systemVersion

        if let type = Self.hardwareIdentifier() {
            productType = type
        }

        await connectAndLoad()
    }

    /// Re-reads everything after the user started a tunnel.
    func refreshSerial() async {
        await connectAndLoad()
    }

    /// Connects to the device, then reads the serial.
    private func connectAndLoad() async {
        guard !busy else { return }
        busy = true
        defer { busy = false }

        let ok = await DeviceConnector.connect { [weak self] line in
            self?.append(line)
        }
        connected = ok

        guard ok else {
            serial = ""
            notice = "The device could not be reached.\nStart LocalDevVPN, then tap Refresh."
            return
        }

        if let value = await SerialReader.read() {
            serial = value
            notice = nil
        } else {
            serial = ""
            notice = "The device could not be read.\nTap Refresh to try again."
        }
    }

    /// The hardware identifier, e.g. `iPhone14,3`.
    private static func hardwareIdentifier() -> String? {
        var info = utsname()
        guard uname(&info) == 0 else { return nil }
        let machine = withUnsafeBytes(of: &info.machine) { raw -> String in
            let bytes = raw.prefix { $0 != 0 }
            return String(decoding: bytes, as: UTF8.self)
        }
        return machine.isEmpty ? nil : machine
    }

    // MARK: - Run

    /// The whole Hide Account flow.
    func run() async {
        guard !busy else { return }
        busy = true
        notice = nil
        log.removeAll()
        defer { busy = false }

        // 1. The device must answer.
        if !connected || serial.isEmpty {
            let ok = await DeviceConnector.connect { [weak self] line in
                self?.append(line)
            }
            connected = ok
            if ok, let value = await SerialReader.read() {
                serial = value
            }
        }
        guard connected, !serial.isEmpty else {
            append("Device not ready.")
            notice = "The device could not be reached.\nStart LocalDevVPN, then tap Refresh."
            return
        }

        // 2. Licensing.
        append("Checking registration...")
        let check = await SerialCheck.check(serial: serial)
        guard check.isAuthorized else {
            append("Not registered.")
            notice = "This device is not registered.\nContact @idevice_channel1 to activate it."
            return
        }
        append("Registered.")

        // 3. Start.
        append("Starting…")

        // 4. Restore the bundled backup.
        append("Applying…")
        do {
            let root = try HideAccountRestore.bundledBackupRoot()
            try HideAccountRestore.verify(root, udid: serial)
            _ = try await RestoreRunner.run(backupRoot: root, sourceIdentifier: serial)
            append("Done.")
            notice = "Done.\nThe device needs to reboot to apply the changes. Tap \"Reboot now\" to restart it."
        } catch {
            append("Failed.")
            notice = "The change could not be applied.\nTry again, or contact @idevice_channel1."
        }
    }

    // MARK: - Log

    private func append(_ line: String) {
        let stamp = Self.timeFormatter.string(from: Date())
        log.append("[\(stamp)] \(line)")
    }

    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        return f
    }()
}

// ============================================================
// iDevicePro TEAM DEVELOPER (SHERZOD99)
// ============================================================
