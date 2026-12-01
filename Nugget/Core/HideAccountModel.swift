// ============================================================
// iDevicePro TEAM
// DEVELOPER: SHERZOD99
// ============================================================

import Foundation
import SwiftUI
import Minimuxer

/// Drives the Hide Account screen: device identity, serial licensing,
/// tunnel bring-up, backup restore and the reboot prompt.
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

        // The serial comes from lockdown through the minimuxer core.
        if let udid = try? await Minimuxer.shared().core.fetchUDID() {
            serial = udid
        }

        if serial.isEmpty {
            append("ERROR: could not read the device serial number (empty).")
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

        // 1. Serial must be readable.
        guard !serial.isEmpty else {
            append("ERROR: could not read the device serial number (empty).")
            notice = "The device serial number could not be read.\nUnlock the phone and try again."
            return
        }

        // 2. Integrity + licensing against the iDevicePro panel.
        append("Checking serial number: \(serial) registration...")

        let verdict = await IntegrityGuard.verify(serial: serial)
        switch verdict {
        case .tampered(let why):
            IntegrityGuard.invalidate()
            append("ERROR: integrity check failed (\(why)).")
            notice = "This copy of the app has been modified and will not run.\nInstall the original build from @idevice_channel1."
            return
        case .ok, .unknown:
            break
        }

        let check = await SerialCheck.check(serial: serial)
        append(check.message)
        guard check.isAuthorized else {
            notice = "This device is not registered.\nContact @idevice_channel1 to activate it."
            return
        }

        // 3. Start.
        append("Starting Hide Account (iOS \(iosVersion))...")

        // 4. Tunnel must already be up (LocalDevVPN / WireGuard + em_proxy).
        let minimuxer = Minimuxer.shared()
        guard await Self.isReady(minimuxer) else {
            append("ERROR: minimuxer is not ready.")
            notice = "The device tunnel is not up.\nStart LocalDevVPN (or WireGuard + em_proxy), then try again."
            return
        }
        append("minimuxer READY.")
        append("Tunnel: \(Tunnel.describe())")

        // 5. Restore the bundled backup.
        append("Restoring prebuilt backup...")
        do {
            let root = try HideAccountRestore.bundledBackupRoot()
            try HideAccountRestore.verify(root, udid: serial)
            _ = try await RestoreRunner.run(backupRoot: root, sourceIdentifier: serial)
            append("Restore complete. Confirm to reboot.")
            notice = "Restore complete.\nThe device needs to reboot to apply the changes. Tap \"Reboot now\" to restart it."
        } catch {
            append("ERROR: \(error.localizedDescription)")
            notice = "Restore failed: \(error.localizedDescription)"
        }
    }

    /// Waits briefly for the minimuxer core to report ready.
    private static func isReady(_ minimuxer: Minimuxer) async -> Bool {
        for _ in 0..<20 {
            if case .success(true) = await minimuxer.core.isReady() { return true }
            try? await Task.sleep(nanoseconds: 500_000_000)
        }
        return false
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
