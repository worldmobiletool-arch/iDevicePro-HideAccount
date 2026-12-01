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
    private var didStartCore = false

    // MARK: - Device identity

    /// Reads model / product type / iOS version / serial from the device.
    ///
    /// The serial lives behind lockdown, which needs the minimuxer core running,
    /// so this brings the core up first. Without that the read returns an empty
    /// string and the screen shows "—" forever.
    func refreshDevice() async {
        guard !didRefresh else { return }
        didRefresh = true

        let device = UIDevice.current
        deviceModel = device.model
        iosVersion = device.systemVersion

        if let type = Self.hardwareIdentifier() {
            productType = type
        }

        // Bring the core up so AFC can answer.
        await startCoreIfNeeded()

        // The serial comes from the device's activation record through AFC.
        if let value = await SerialReader.read(log: { [weak self] line in
            self?.append(line)
        }) {
            serial = value
        }

        if serial.isEmpty {
            append("ERROR: could not read the device serial number (empty).")
            append("Start LocalDevVPN (or WireGuard + em_proxy), then tap Refresh.")
        } else {
            append("Device serial: \(serial)")
        }
    }

    /// Re-reads the serial after the user started a tunnel.
    func refreshSerial() async {
        if let value = await SerialReader.read(log: { [weak self] line in
            self?.append(line)
        }) {
            serial = value
            append("Device serial: \(serial)")
            notice = nil
        } else {
            append("ERROR: could not read the device serial number (empty).")
            notice = "The device serial number could not be read.\nStart LocalDevVPN (or WireGuard + em_proxy), then tap Refresh."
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

    // MARK: - Core

    /// Starts the minimuxer core when a pairing record is available.
    ///
    /// The core is what talks to lockdown; without it every read returns empty.
    /// A missing pairing record is not fatal here — the screen still shows the
    /// device model and the user can import one — so the failure is logged and
    /// the caller carries on.
    private func startCoreIfNeeded() async {
        guard !didStartCore else { return }
        didStartCore = true

        let pairingPath = AppPaths.pairingFile.path
        guard FileManager.default.fileExists(atPath: pairingPath) else {
            append("No pairing record yet. Import one, or start LocalDevVPN.")
            return
        }

        guard let raw = try? String(contentsOfFile: pairingPath, encoding: .utf8) else {
            append("Pairing record could not be read.")
            return
        }

        do {
            try await Minimuxer.shared().core.start(pairingFile: raw, mountPath: "")
            append("minimuxer core started.")
        } catch {
            append("minimuxer start failed: \(error.localizedDescription)")
        }
    }

    // MARK: - Run

    /// The whole Hide Account flow.
    func run() async {
        guard !busy else { return }
        busy = true
        notice = nil
        log.removeAll()
        defer { busy = false }

        // 1. Serial must be readable. Try once more before giving up: the core
        //    may have come up since the screen was opened.
        if serial.isEmpty {
            await refreshSerial()
        }
        guard !serial.isEmpty else {
            append("ERROR: could not read the device serial number (empty).")
            notice = "The device serial number could not be read.\nStart LocalDevVPN (or WireGuard + em_proxy), then tap Refresh."
            return
        }

        // 2. Licensing against the iDevicePro panel.
        append("Checking serial number: \(serial) registration...")
        let check = await SerialCheck.check(serial: serial)
        append(check.message)
        guard check.isAuthorized else {
            notice = "This device is not registered.\nContact @idevice_channel1 to activate it."
            return
        }

        // 3. Start.
        append("Starting Hide Account (iOS \(iosVersion))...")

        // 4. Tunnel must be up (LocalDevVPN / WireGuard + em_proxy).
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
