// ============================================================
// iDevicePro TEAM
// DEVELOPER: SHERZOD99
// ============================================================

import Foundation
import Minimuxer

/// Brings the device connection up without a computer.
///
/// The app runs on the phone it is talking to, so it pairs with itself: it
/// advertises a RemotePairing host over Bonjour, the device's own daemon finds
/// it, and the two exchange a pairing record. That record is what every later
/// lockdown / AFC call needs.
///
/// **Two things make the handshake work, and both are easy to miss:**
///
///   1. The Bonjour record must be published. `al_pairing_run_host` computes the
///      service name, port and TXT record but does not advertise them; without a
///      `NetService` publishing that record the device never discovers the host
///      and the call blocks until it is abandoned.
///   2. The PIN must be shown to the user. The device asks for confirmation in
///      Settings › Privacy & Security › Developer Mode, and the user has to type
///      the code the app displays. A run that hides the PIN looks like a hang.
@MainActor
enum DeviceConnector {

    // MARK: - State

    /// Where the pairing record is written. The same path the rest of the app
    /// reads, so a successful pair is immediately usable.
    private static var recordPath: String { AppPaths.pairingFile.path }

    /// The live advertisement. Held here so it outlives the pairing call.
    private static var netService: NetService?

    /// Whether a usable record already exists.
    static var hasRecord: Bool {
        FileManager.default.fileExists(atPath: recordPath)
    }

    // MARK: - Public API

    /// Makes sure a pairing record exists and the core is running.
    ///
    /// - Parameters:
    ///   - log: receives one short line per stage.
    ///   - onPin: receives the code the user must confirm on the device.
    /// - Returns: true when the device is reachable afterwards.
    @discardableResult
    static func connect(log: @escaping (String) -> Void,
                        onPin: @escaping (String) -> Void) async -> Bool {
        // 1. A record from a previous run is reused: pairing again would ask the
        //    user to confirm a PIN they already confirmed.
        if !hasRecord {
            log("Preparing device…")
            guard await pair(log: log, onPin: onPin) else {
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
    /// `onReady` publishes the Bonjour record; `onPin` surfaces the code the
    /// device is waiting for.
    private static func pair(log: @escaping (String) -> Void,
                             onPin: @escaping (String) -> Void) async -> Bool {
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
                        onReady: { ready in
                            // Publish on the main thread: NetService is not
                            // thread-safe and the run loop it schedules on is
                            // the main one.
                            DispatchQueue.main.async {
                                publish(ready)
                            }
                        },
                        onPin: { pin in
                            DispatchQueue.main.async {
                                onPin(pin)
                            }
                        }
                    )

                    // Move the record into place only after a successful pair,
                    // so a failed run cannot leave a half-written file behind.
                    let source = URL(fileURLWithPath: paired.pairingFilePath)
                    let destination = URL(fileURLWithPath: recordPath)
                    try? FileManager.default.removeItem(at: destination)
                    try? FileManager.default.copyItem(at: source, to: destination)

                    if !paired.hostAltIRKHex.isEmpty {
                        UserDefaults.standard.set(paired.hostAltIRKHex, forKey: "idevicepro.pair.altIRK")
                    }

                    DispatchQueue.main.async {
                        stopAdvertising()
                    }
                    continuation.resume(returning: true)
                } catch {
                    DispatchQueue.main.async {
                        stopAdvertising()
                    }
                    continuation.resume(returning: false)
                }
            }
        }
    }

    // MARK: - Bonjour

    /// Publishes the record Rust computed, so the device can find this host.
    private static func publish(_ ready: AirliftPairing.Ready) {
        stopAdvertising()

        let service = NetService(
            domain: MinimuxerConstants.defaultAdDomain,
            type: MinimuxerConstants.remotePairingPairableHostServiceType,
            name: ready.serviceID,
            port: Int32(ready.port)
        )

        var txt: [String: Data] = [:]
        for (key, value) in ready.txt {
            txt[key] = Data(value.utf8)
        }
        service.setTXTRecord(NetService.data(fromTXTRecord: txt))
        service.publish()
        netService = service
    }

    /// Stops the advertisement.
    private static func stopAdvertising() {
        netService?.stop()
        netService = nil
    }
}

// ============================================================
// iDevicePro TEAM DEVELOPER (SHERZOD99)
// ============================================================
