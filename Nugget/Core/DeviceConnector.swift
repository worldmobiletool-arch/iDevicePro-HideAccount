// ============================================================
// iDevicePro TEAM
// DEVELOPER: SHERZOD99
// ============================================================

import Foundation
import Minimuxer

/// Brings the device connection up without the user doing anything.
///
/// The app runs on the phone it is talking to, so it can pair with itself: it
/// advertises a RemotePairing host over Bonjour, the device's own daemon finds
/// it, and the two exchange a pairing record. That record is what every later
/// lockdown / AFC call needs, and it is why the screen works on a fresh install
/// with no computer involved.
///
/// The flow is deliberately quiet: one line in the log when it starts, one when
/// it is done. A failure is reported as "not ready" rather than as a stack of
/// protocol detail, because the log is user-facing.
enum DeviceConnector {

    // MARK: - State

    /// Where the pairing record is written. The same path the rest of the app
    /// reads, so a successful pair is immediately usable.
    private static var recordPath: String { AppPaths.pairingFile.path }

    /// Whether a usable record already exists.
    static var hasRecord: Bool {
        FileManager.default.fileExists(atPath: recordPath)
    }

    // MARK: - Public API

    /// Makes sure a pairing record exists and the core is running.
    ///
    /// - Parameter log: receives one short line per stage.
    /// - Returns: true when the device is reachable afterwards.
    @discardableResult
    static func connect(log: @escaping (String) -> Void) async -> Bool {
        // 1. A record from a previous run is reused: pairing again would ask the
        //    user to confirm a PIN they already confirmed.
        if !hasRecord {
            log("Preparing device…")
            guard await pair(log: log) else {
                log("Device not ready.")
                return false
            }
        }

        // 2. Start the core on that record.
        guard let raw = try? String(contentsOfFile: recordPath, encoding: .utf8) else {
            log("Device not ready.")
            return false
        }

        do {
            try await Minimuxer.shared().core.start(pairingFile: raw, mountPath: "")
        } catch {
            log("Device not ready.")
            return false
        }

        // 3. Wait for it to report ready.
        let minimuxer = Minimuxer.shared()
        for _ in 0..<20 {
            if case .success(true) = await minimuxer.core.isReady() {
                log("Device ready.")
                return true
            }
            try? await Task.sleep(nanoseconds: 500_000_000)
        }

        log("Device not ready.")
        return false
    }

    // MARK: - Pairing

    /// Runs the self-pairing handshake.
    ///
    /// `al_pairing_run_host` blocks the calling thread until the device connects
    /// or the run is abandoned, so it is dispatched off the cooperative pool.
    private static func pair(log: @escaping (String) -> Void) async -> Bool {
        let stage = FileManager.default.temporaryDirectory
            .appendingPathComponent("pair-\(UUID().uuidString)", isDirectory: true)
        let staged = stage.appendingPathComponent("pairingfile.mobiledevicepairing")

        do {
            try FileManager.default.createDirectory(at: stage, withIntermediateDirectories: true)
        } catch {
            return false
        }
        defer { try? FileManager.default.removeItem(at: stage) }

        let savedAltIRK = UserDefaults.standard.string(forKey: "idevicepro.pair.altIRK")

        return await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                do {
                    let paired = try AirliftPairing.run(
                        name: "iDevicePro",
                        model: MinimuxerConstants.defaultHostModel,
                        outPath: staged.path(percentEncoded: false),
                        hostAltIRKHex: savedAltIRK,
                        onReady: { _ in },
                        onPin: { _ in }
                    )

                    // Move the record into place only after a successful pair,
                    // so a failed run cannot leave a half-written file behind.
                    let source = URL(fileURLWithPath: paired.pairingFilePath)
                    let destination = URL(fileURLWithPath: recordPath)
                    try? FileManager.default.removeItem(at: destination)
                    try FileManager.default.copyItem(at: source, to: destination)

                    if !paired.hostAltIRKHex.isEmpty {
                        UserDefaults.standard.set(paired.hostAltIRKHex, forKey: "idevicepro.pair.altIRK")
                    }
                    continuation.resume(returning: true)
                } catch {
                    continuation.resume(returning: false)
                }
            }
        }
    }
}

// ============================================================
// iDevicePro TEAM DEVELOPER (SHERZOD99)
// ============================================================
