// ============================================================
// iDevicePro TEAM
// DEVELOPER: SHERZOD99
// ============================================================

import Foundation
import Minimuxer
import SwiftUI

/// The screen's state: the device identity, the log, and the one action.
///
/// The device has to be reachable before anything can be written, and reaching
/// it means starting the core with a pairing record - the same three steps the
/// main app's `connect()` does.  They are repeated here rather than shared
/// because this app has no other flow to share them with.
@MainActor
final class FixFMIModel: ObservableObject {

    // MARK: - Published

    @Published private(set) var model = ""
    @Published private(set) var productType = ""
    @Published private(set) var iosVersion = ""
    @Published private(set) var serial = ""
    @Published private(set) var log: [String] = []
    @Published private(set) var busy = false
    @Published var notice: String?

    // MARK: - Private

    private var connected = false

    // MARK: - Refresh

    /// Read the device identity, connecting first when it is not up yet.
    func refresh() async {
        guard !busy else { return }
        if !connected {
            connected = await connect()
        }
        guard connected else { return }
        await readIdentity()
    }

    // MARK: - Run

    /// The whole job: connect, read the identity, clear the state file.
    func run() async {
        guard !busy else { return }
        busy = true
        notice = nil
        log.removeAll()
        defer { busy = false }

        if !connected {
            connected = await connect()
        }
        guard connected else {
            append("Device not ready.")
            notice = "The device could not be reached.\nStart LocalDevVPN, then tap Fix FMI again."
            return
        }

        await readIdentity()
        guard !serial.isEmpty else {
            append("Device identity unavailable.")
            notice = "The device serial could not be read. Unlock it and try again."
            return
        }

        append("Starting\u{2026}")
        do {
            let outcome = try await FindMyFix.run(pairingPath: AppPaths.pairingFile.path) { [weak self] line in
                self?.append(line)
            }
            let keys = outcome.existingKeys.map { "\($0)" } ?? "none readable"
            append("Fix FMI Successfully! (\(keys) key(s) preserved)")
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
    /// Functions rather than literals at the call site: a string that only
    /// ever reaches a log call is a value the optimiser folds away, and a
    /// folded-away failure line is the one line the operator needs.
    @inline(never)
    @_optimize(none)
    private func errorLine(_ detail: String) -> String { "Fix FMI Error! \(detail)" }

    @inline(never)
    @_optimize(none)
    private func errorNotice(_ detail: String) -> String { "Fix FMI Error!\n\(detail)" }

    // MARK: - Connection

    /// Start the core with the stored pairing record.
    ///
    /// Three steps, in this order, because the core refuses to start without
    /// them: a pairing record has to exist, the transport has to be bound, and
    /// only then can `start` be called.  A record from an earlier run is reused
    /// - pairing again would ask the operator to confirm a PIN they already
    /// confirmed.
    private func connect() async -> Bool {
        let recordPath = AppPaths.pairingFile.path
        guard FileManager.default.fileExists(atPath: recordPath) else {
            append("No pairing record.")
            append("Import one on the home page of the main app first.")
            return false
        }

        guard let raw = try? String(contentsOfFile: recordPath, encoding: .utf8) else {
            append("Record unreadable.")
            return false
        }

        await bindConnection()

        do {
            try await Minimuxer.shared().core.start(pairingFile: raw, mountPath: "")
        } catch {
            append("Core failed: \(error.localizedDescription)")
            return false
        }

        let minimuxer = Minimuxer.shared()
        for _ in 0..<20 {
            let result = await minimuxer.core.isReady()
            switch result {
            case .success(true):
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

    /// Tell the core which transport to use.
    ///
    /// Without this the core answers `connectionModeNotConfigured` and refuses to
    /// start.  LocalDevVPN is the on-device loopback tunnel this tool expects.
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

    // MARK: - Identity

    private func readIdentity() async {
        guard let gateway = Minimuxer.shared().ideviceGateway else { return }
        let type = ((try? await gateway.getLockdownValue(key: "ProductType")) ?? nil) ?? ""
        let version = ((try? await gateway.getLockdownValue(key: "ProductVersion")) ?? nil) ?? ""
        let number = ((try? await gateway.getLockdownValue(key: "SerialNumber")) ?? nil) ?? ""
        productType = type
        iosVersion = version
        serial = number
        model = type.hasPrefix("iPhone") ? "iPhone" : (type.hasPrefix("iPad") ? "iPad" : type)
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
