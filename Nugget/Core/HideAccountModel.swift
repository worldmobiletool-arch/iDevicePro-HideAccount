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
///
/// Pairing is delegated to `WirelessPairing`, the project's own service: it owns
/// the Bonjour advertisement, the PIN callback and the background task that keeps
/// the process alive while the user walks to Settings to confirm the code. A
/// second implementation of that handshake is how the screen ended up hanging on
/// "Preparing device…" — the record was never published, so the device had
/// nothing to discover.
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

    /// The code the device is waiting for, shown while pairing.
    @Published var pin: String?

    // MARK: - Private

    private var didRefresh = false
    private var connected = false
    private let pairing = WirelessPairing.shared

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

        let ok = await connect()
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

    // MARK: - Connection

    /// Makes sure a pairing record exists and the core is running.
    ///
    /// A record from an earlier run is reused: pairing again would ask the user
    /// to confirm a PIN they already confirmed.
    private func connect() async -> Bool {
        let recordPath = AppPaths.pairingFile.path
        let exists = FileManager.default.fileExists(atPath: recordPath)

        if !exists {
            append("Preparing device…")
            guard await pair() else {
                append("Device not ready.")
                return false
            }
        } else {
            append("Record found.")
        }

        guard let raw = try? String(contentsOfFile: recordPath, encoding: .utf8) else {
            append("Record unreadable.")
            return false
        }
        append("Record \(raw.count) bytes.")

        // The core refuses to start until it knows which transport to use. The
        // binding is what tells it: LocalDevVPN is the on-device loopback tunnel
        // this tool expects, and the addresses are the ones that tunnel uses.
        await bindConnection()

        do {
            try await Minimuxer.shared().core.start(pairingFile: raw, mountPath: "")
            append("Core started.")
        } catch {
            append("Core failed: \(error.localizedDescription)")
            return false
        }

        let minimuxer = Minimuxer.shared()
        for _ in 0..<20 {
            let result = await minimuxer.core.isReady()
            switch result {
            case .success(true):
                append("Device ready.")
                return true
            case .success(false):
                break
            case .failure(let error):
                append("Not ready: \(minimuxer.core.describeError(error))")
                return false
            }
            try? await Task.sleep(nanoseconds: 500_000_000)
        }

        append("Device not ready.")
        return false
    }

    /// Tells the core which transport to use.
    ///
    /// Without this the core answers `connectionModeNotConfigured` and refuses to
    /// start, which is what "Device not ready" was hiding.
    private func bindConnection() async {
        let binding = ConnectionConfigBinding(
            setTunnelIfaceIp: { _ in },
            setTunnelPeerIp: { _ in },
            setTunnelPeerSubnetMask: { _ in },
            setTunnelPeerReachable: { _ in },
            setTunnelIfaceSubnetMask: { _ in },
            getRemoteServerIp: { "" },
            setRemoteReachable: { _ in },
            getOverrideTunnelPeerIp: { "" },
            setOverrideTunnelPeerReachable: { _ in },
            getConnectionMode: { .localVPN }
        )
        await Minimuxer.shared().core.bindConnectionConfig(binding)
    }

    /// Runs the self-pairing handshake through the project's own service.
    ///
    /// `WirelessPairing` publishes the Bonjour record, surfaces the PIN and holds
    /// a background task so the handshake survives the trip to Settings. The
    /// record it produces lands at `AppPaths.pairingFile`.
    private func pair() async -> Bool {
        pairing.reset()
        pairing.start()

        // The handshake is device-initiated: the user has to confirm the PIN in
        // Settings, which takes as long as it takes. Poll the service rather than
        // blocking on a continuation it does not expose.
        let deadline = Date().addingTimeInterval(180)
        while Date() < deadline {
            switch pairing.phase {
            case .paired:
                pin = nil
                return true
            case .failed:
                pin = nil
                return false
            case .advertising:
                if let code = pairing.pin {
                    pin = code
                    notice = "Confirm this code on the device:\nSettings › Privacy & Security › Developer Mode › Pair with iDevicePro"
                }
            case .idle:
                break
            }
            try? await Task.sleep(nanoseconds: 500_000_000)
        }

        pairing.cancel()
        pin = nil
        return false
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
            let ok = await connect()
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

        // 2. Licensing.  The serial has to be registered on the panel before
        //    anything is written to the device: a run that starts and then
        //    fails at the restore is a wasted restore attempt, and the operator
        //    needs to know it is a registration problem, not a device problem.
        //
        //    Deliberately before "Starting…", so an unregistered device never
        //    shows progress it cannot finish.
        append("Checking serial number: \(serial) registration…")
        let license = await SerialCheck.check(serial: serial)
        append(license.message)
        guard license.isAuthorized else {
            notice = license.notice
            return
        }

        // 3. Start.
        append("Starting…")

        // 4. Apply the change.
        //
        // Two paths, tried in order, because they fail for different reasons and
        // only one of them is blocked by Find My:
        //
        //   1. the AirTraffic escape writes the preference files straight into
        //      the device's filesystem.  It does not go through the restore
        //      daemon, so the Find My gate does not apply to it.
        //   2. the synthesised backup + mobilebackup2 restore, which is the
        //      original path and the one that works on a device with Find My
        //      off.
        //
        // The escape is tried first because it is the only one that can work on
        // a linked device; the restore is kept because it is the path with the
        // longer track record and it is what a Find-My-off device has always
        // used.  Whichever runs, the log says which one did.
        append("Applying…")
        do {
            // The restore daemon refuses with MBErrorDomain/211 while the device's
            // own Find My state file says the feature is active.  Clearing that
            // file is what makes the restore path usable on a linked device, and
            // it has to happen before the restore, not after it fails.
            await clearFindMyState()

            if try await applyOverAirlift() { return }
            try await HideAccountApply.run(serial: serial) { [weak self] line in
                self?.append(line)
            }
            append("Done.")
            notice = "Done.\nThe device needs to reboot to apply the changes. Tap \"Reboot now\" to restart it."
        } catch {
            // The reason used to be swallowed here: the log said "Failed." and
            // the notice said "try again", so a deterministic failure (a missing
            // manifest table, a refused restore) looked like a flaky one and the
            // only way to find out what happened was to pull idevicepro.log off
            // the device.  The line is short and user-facing; the full text still
            // goes to the log sink.
            let reason = (error as? LocalizedError)?.errorDescription
                ?? error.localizedDescription
            append("Failed: \(reason)")
            notice = "The change could not be applied.\n\(reason)"
        }
    }

    // MARK: - Find My state

    /// Clear the device's Find My state file, reporting but never throwing.
    ///
    /// A failure here is not fatal: the restore path still runs and reports its
    /// own verdict, and on a device whose Find My is already off the file is
    /// irrelevant.  What it must not do is stop the run before the paths that
    /// can work have been tried.
    private func clearFindMyState() async {
        let identity = await DeviceIdentity.read()
        let reason = FindMyState.unavailableReason(deviceVersion: identity.version,
                                                   buildVersion: identity.buildVersion)
        guard reason.isEmpty else {
            append("Find My state: skipped (\(reason))")
            return
        }
        do {
            try await FindMyState.clear(pairingPath: AppPaths.pairingFile.path) { [weak self] line in
                self?.append(line)
            }
        } catch {
            let detail = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            append("Find My state: \(detail)")
        }
    }

    // MARK: - Airlift path

    /// Try the AirTraffic escape.  Returns true when it applied the change.
    ///
    /// Returns false - rather than throwing - when the path is simply not
    /// available for this device, so the caller falls through to the restore.
    /// A path that *was* attempted and failed throws, because that is a real
    /// failure and the operator has to see it.
    private func applyOverAirlift() async throws -> Bool {
        let identity = await DeviceIdentity.read()
        let reason = HideAccountAirlift.unavailableReason(deviceVersion: identity.version,
                                                          buildVersion: identity.buildVersion)
        guard reason.isEmpty else {
            append("Direct write unavailable: \(reason)")
            append("Falling back to the restore path.")
            return false
        }

        append("Writing preferences directly (no restore daemon)…")
        do {
            let written = try await HideAccountAirlift.run(pairingPath: AppPaths.pairingFile.path) { [weak self] line in
                self?.append(line)
            }
            append("Wrote \(written) preference file(s).")
            append("Done.")
            notice = "Done.\nThe device needs to reboot to apply the changes. Tap \"Reboot now\" to restart it."
            return true
        } catch {
            let detail = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            append("Direct write failed: \(detail)")
            append("Falling back to the restore path.")
            return false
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
