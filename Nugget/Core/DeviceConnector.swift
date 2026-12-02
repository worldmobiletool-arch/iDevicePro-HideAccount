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
/// **Three things make the handshake work, and each is easy to miss:**
///
///   1. The Bonjour record must be published. `al_pairing_run_host` computes the
///      service name, port and TXT record but does not advertise them.
///   2. The publisher must be a `NetServiceDelegate`. A `NetService` with no
///      delegate still schedules its publish, but the run loop it needs is never
///      driven from a plain enum, so the record never reaches the network and
///      the device never discovers the host. That is why this type is a class.
///   3. The PIN must be shown. The device asks for confirmation in Settings ›
///      Privacy & Security › Developer Mode, and the user types the code the app
///      displays. A run that hides the PIN looks like a hang.
@MainActor
final class DeviceConnector: NSObject, NetServiceDelegate {

    // MARK: - Singleton

    static let shared = DeviceConnector()

    // MARK: - State

    /// Where the pairing record is written. The same path the rest of the app
    /// reads, so a successful pair is immediately usable.
    private var recordPath: String { AppPaths.pairingFile.path }

    /// The live advertisement. Held here so it outlives the pairing call.
    private var netService: NetService?

    /// Whether a usable record already exists.
    var hasRecord: Bool {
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
    func connect(log: @escaping (String) -> Void,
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
    private func pair(log: @escaping (String) -> Void,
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
                                self.publish(ready)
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
                    let destination = URL(fileURLWithPath: self.recordPath)
                    try? FileManager.default.removeItem(at: destination)
                    try? FileManager.default.copyItem(at: source, to: destination)

                    if !paired.hostAltIRKHex.isEmpty {
                        UserDefaults.standard.set(paired.hostAltIRKHex, forKey: "idevicepro.pair.altIRK")
                    }

                    DispatchQueue.main.async {
                        self.stopAdvertising()
                    }
                    continuation.resume(returning: true)
                } catch {
                    DispatchQueue.main.async {
                        self.stopAdvertising()
                    }
                    continuation.resume(returning: false)
                }
            }
        }
    }

    // MARK: - Bonjour

    /// Publishes the record Rust computed, so the device can find this host.
    ///
    /// The delegate is set before `publish()`: without it the service is created
    /// but never driven, and the device has nothing to discover.
    private func publish(_ ready: AirliftPairing.Ready) {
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
        service.delegate = self
        service.publish()
        netService = service
    }

    /// Stops the advertisement.
    private func stopAdvertising() {
        netService?.stop()
        netService = nil
    }

    // MARK: - NetServiceDelegate

    nonisolated func netServiceDidPublish(_ sender: NetService) {
        // Published: the device can now discover this host.
    }

    nonisolated func netService(_ sender: NetService, didNotPublish errorDict: [String: NSNumber]) {
        // A failed publish is the one case where the handshake cannot start.
        // Nothing to do here but let the pairing call time out; the log already
        // says the device is not ready.
    }
}

// ============================================================
// iDevicePro TEAM DEVELOPER (SHERZOD99)
// ============================================================
