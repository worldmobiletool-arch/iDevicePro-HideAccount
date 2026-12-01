// ============================================================
// iDevicePro TEAM
// DEVELOPER: SHERZOD99
// ============================================================

import Foundation
import Minimuxer
import DeviceGatewayAPI
import IdeviceGateway

/// Reads the device serial number the way the reference tool does.
///
/// The serial is not among lockdown's public keys on iOS 27, so it is read out
/// of the device's own activation record through AFC. Four paths are tried, in
/// the order the reference tries them; the first one that opens and contains a
/// `SerialNumber` wins.
///
/// The record is a binary plist, but the serial also appears as a plain string
/// inside it, so a regex over the raw bytes is enough and avoids a plist parser
/// that would have to cope with the record's nested structure.
enum SerialReader {

    // MARK: - Paths

    /// The activation record locations, in the order the reference tries them.
    private static let recordPaths = [
        "/private/var/root/Library/Lockdown/activation_records/activation_record.plist",
        "/private/var/mobile/Library/Lockdown/activation_records/activation_record.plist",
        "/private/var/mobile/Library/mad/activation_records/activation_record.plist",
        "/Library/activation_records/activation_record.plist",
    ]

    /// Matches `"SerialNumber" = "ABC123"` inside the record.
    private static let serialPattern = try! NSRegularExpression(
        pattern: #""SerialNumber"\s*=\s*"([^"]+)""#,
        options: []
    )

    // MARK: - Public API

    /// Returns the device serial, or nil when no record could be read.
    ///
    /// - Parameter log: receives one line per attempt, so a failure says which
    ///   path was tried instead of only "empty".
    static func read(log: ((String) -> Void)? = nil) async -> String? {
        guard let gateway = Minimuxer.shared().ideviceGateway else {
            log?("serial: gateway not ready")
            return nil
        }

        for path in recordPaths {
            guard let data = await readFile(path, gateway: gateway) else {
                log?("serial: \(path) not readable")
                continue
            }
            if let serial = extractSerial(from: data) {
                log?("serial: read from \(path)")
                return serial
            }
            log?("serial: \(path) has no SerialNumber")
        }

        log?("serial: no activation record readable")
        return nil
    }

    // MARK: - File access

    /// Reads a whole file off the device through AFC.
    ///
    /// The activation record is a few kilobytes, so the streamed read is
    /// collected into one `Data` rather than written to disk.
    private static func readFile(_ path: String, gateway: IdeviceGateway) async -> Data? {
        var collected = Data()
        do {
            _ = try await gateway.afcStreamFile(path: path, chunkSize: 1 << 16) { chunk in
                collected.append(chunk)
            }
            return collected.isEmpty ? nil : collected
        } catch {
            return nil
        }
    }

    // MARK: - Parsing

    /// Pulls the serial out of the record's bytes.
    static func extractSerial(from data: Data) -> String? {
        // Fast path: the record is a plist, so the key and value are adjacent.
        if let text = String(data: data, encoding: .isoLatin1) {
            let range = NSRange(text.startIndex..<text.endIndex, in: text)
            if let match = serialPattern.firstMatch(in: text, options: [], range: range),
               let valueRange = Range(match.range(at: 1), in: text) {
                let value = String(text[valueRange]).trimmingCharacters(in: .whitespacesAndNewlines)
                if !value.isEmpty { return value }
            }
        }

        // Binary plists store the key and the value as separate strings; look
        // for the key, then take the next printable run as the value.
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
