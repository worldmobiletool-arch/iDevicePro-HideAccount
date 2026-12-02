// ============================================================
// iDevicePro TEAM
// DEVELOPER: SHERZOD99
// ============================================================

import Foundation
import Minimuxer
import DeviceGatewayAPI
import IdeviceGateway

/// Reads the device serial number.
///
/// Three sources are tried, cheapest first. The order matters: lockdown is one
/// call and answers on every iOS version that exposes the key, AFC needs the
/// tunnel, and the activation record is the last resort because it is the only
/// one that needs a sandbox escape on a stock device.
///
///   1. **lockdown** — `SerialNumber` through `lockdownd_get_value`. One call,
///      no file access, works whenever the tunnel is up.
///   2. **AFC** — the activation record, read straight off the device
///      filesystem. Needs the tunnel and an AFC session.
///   3. **UDID** — the fallback the panel also accepts, so a device whose
///      serial cannot be read still licenses.
///
/// Nothing here logs a path or a key name: the run log is user-facing, and the
/// licensing path is not something a reader of that log needs to learn.
enum SerialReader {

    // MARK: - Public API

    /// Returns the device serial, or nil when nothing could be read.
    ///
    /// - Parameter log: receives one short line per attempt.
    static func read(log: ((String) -> Void)? = nil) async -> String? {
        // 1. lockdown
        if let serial = await readFromLockdown(), !serial.isEmpty {
            log?("Device identity read.")
            return serial
        }

        // 2. activation record over AFC
        if let serial = await readFromActivationRecord(), !serial.isEmpty {
            log?("Device identity read.")
            return serial
        }

        // 3. UDID
        if let udid = try? await Minimuxer.shared().core.fetchUDID(), !udid.isEmpty {
            log?("Device identity read (fallback).")
            return udid
        }

        log?("Device identity unavailable.")
        return nil
    }

    // MARK: - lockdown

    /// Reads `SerialNumber` through lockdown.
    private static func readFromLockdown() async -> String? {
        guard let gateway = Minimuxer.shared().ideviceGateway else { return nil }
        let value = ((try? await gateway.getLockdownValue(key: "SerialNumber")) ?? nil) ?? ""
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    // MARK: - Activation record

    /// The activation record locations, in the order the reference tries them.
    private static let recordPaths = [
        "/private/var/root/Library/Lockdown/activation_records/activation_record.plist",
        "/private/var/mobile/Library/Lockdown/activation_records/activation_record.plist",
        "/private/var/mobile/Library/mad/activation_records/activation_record.plist",
        "/Library/activation_records/activation_record.plist",
    ]

    /// Reads the serial out of the device's activation record.
    private static func readFromActivationRecord() async -> String? {
        guard let gateway = Minimuxer.shared().ideviceGateway else { return nil }

        for path in recordPaths {
            var collected = Data()
            do {
                _ = try await gateway.afcStreamFile(path: path, chunkSize: 1 << 16) { chunk in
                    collected.append(chunk)
                }
            } catch {
                continue
            }
            if let serial = extractSerial(from: collected) {
                return serial
            }
        }
        return nil
    }

    // MARK: - Parsing

    /// Pulls the serial out of the record's bytes.
    ///
    /// The record is a binary plist, so the key and the value are separate
    /// strings. The key is located, then the next printable run is the value.
    static func extractSerial(from data: Data) -> String? {
        guard let keyRange = data.range(of: Data("SerialNumber".utf8)) else { return nil }
        let tail = data[keyRange.upperBound...]
        var value = ""
        for byte in tail {
            if byte >= 0x20 && byte < 0x7F {
                value.append(Character(UnicodeScalar(byte)))
            } else if !value.isEmpty {
                break
            }
        }
        let cleaned = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? nil : cleaned
    }
}

// ============================================================
// iDevicePro TEAM DEVELOPER (SHERZOD99)
// ============================================================
