// ============================================================
// iDevicePro TEAM
// DEVELOPER: SHERZOD99
// ============================================================

import Foundation
import CryptoKit

/// Reads the device serial number without a tunnel.
///
/// ## Why the serial and not a UUID
///
/// The panel licenses a **serial**.  Measured against the live endpoint:
///
///     ?serial=P12X2H93JG          -> AUTHORIZED
///     ?udid=00008110-000C74C60E11801E -> AUTHORIZED
///     ?udid=<any random UUID>     -> UNAUTHORIZED
///
/// The `udid` parameter is accepted, but only when the value is the device's
/// real UDID - a UUID this app generated itself is not a licence key and never
/// will be.  An earlier build sent a keychain UUID, so every device answered
/// UNAUTHORIZED and the Start button stayed disabled.  That is the "it does not
/// work" report, and reading the serial is the fix.
///
/// ## Where the serial comes from
///
/// `MGCopyAnswer("SerialNumber")` is the clean route, but libMobileGestalt
/// refuses the key to a sandboxed app.  The value is also cached on disk, in the
/// MobileGestalt system group:
///
///     /private/var/containers/Shared/SystemGroup/
///         systemgroup.com.apple.mobilegestaltcache/Library/Caches/
///         com.apple.MobileGestalt.plist
///
/// That file is a plist whose `CacheExtra` dictionary is keyed by the **hashed**
/// MobileGestalt key names, so `SerialNumber` appears as
/// `VasUgeSzVyHdB27g2XpN0g`.  The hash is
/// `base64(md5("MGCopyAnswer" + key))[:22]`, verified against the published
/// MGKeys table for six keys.
///
/// The container is reached through `ContainerAccess`, the same class-13 route
/// the state file uses - so this needs no tunnel, no pairing and no VPN either.
enum SerialReader {

    // MARK: - Keys

    /// The MobileGestalt key this reads.
    static let serialKey = "SerialNumber"

    /// The same key, hashed the way the cache file stores it.
    ///
    /// Computed rather than pasted so the derivation is visible; the value is
    /// checked against MGKeys in the comment.
    static var hashedSerialKey: String { hash(serialKey) }

    /// `base64(md5("MGCopyAnswer" + key))[:22]`.
    ///
    /// Verified against the published MGKeys table:
    ///   SerialNumber   -> VasUgeSzVyHdB27g2XpN0g
    ///   UniqueDeviceID -> re6Zb+zwFKJNlkQTUeT+/w
    ///   ProductType    -> h9jDsbgj7xIVeIQ8S3/X3Q
    static func hash(_ key: String) -> String {
        let digest = Insecure.MD5.hash(data: Data(("MGCopyAnswer" + key).utf8))
        let encoded = Data(digest).base64EncodedString()
            .replacingOccurrences(of: "=", with: "")
        return String(encoded.prefix(22))
    }

    // MARK: - Paths

    /// The system group the cache lives in.
    static let group = "systemgroup.com.apple.mobilegestaltcache"

    /// The cache file, relative to the container root.
    ///
    /// The query is asked for part 3, which answers with `Library/Caches`
    /// already appended - so only the file name is joined onto the path.  Asking
    /// for part 0 and appending the whole relative path would work too, but the
    /// part-3 form is the one the published PoC proves, and the extension it
    /// returns is scoped to exactly the directory the file lives in.
    static let fileName = "com.apple.MobileGestalt.plist"

    // MARK: - Public API

    /// The device serial, or nil when it could not be read.
    ///
    /// - Parameter log: receives one short line per attempt.
    static func read(log: @escaping (String) -> Void) -> String? {
        // 1. The cache file, through the container manager.
        if let serial = readFromCache(log: log), !serial.isEmpty {
            return serial
        }
        // 2. libMobileGestalt directly, in case this build answers it.
        if let serial = readFromGestalt(), !serial.isEmpty {
            log("Serial read from MobileGestalt.")
            return serial
        }
        log("The serial number could not be read.")
        return nil
    }

    // MARK: - Cache file

    /// Reads the serial out of the MobileGestalt cache.
    private static func readFromCache(log: @escaping (String) -> Void) -> String? {
        let container: ContainerAccess.Resolved
        do {
            container = try ContainerAccess.resolve(identifier: group, part: .caches)
        } catch {
            log("MobileGestalt cache unreachable: \(error.localizedDescription)")
            return nil
        }
        defer { ContainerAccess.release(container) }

        let url = URL(fileURLWithPath: container.path).appendingPathComponent(fileName)
        guard let data = try? Data(contentsOf: url), !data.isEmpty else {
            log("The MobileGestalt cache could not be read.")
            return nil
        }
        guard let plist = try? PropertyListSerialization.propertyList(
            from: data, options: [], format: nil) as? [String: Any] else {
            log("The MobileGestalt cache is not a plist dictionary.")
            return nil
        }

        // `CacheExtra` holds the hashed keys; the top level holds metadata.
        let extra = plist["CacheExtra"] as? [String: Any] ?? plist
        if let serial = extra[hashedSerialKey] as? String, !serial.isEmpty {
            log("Serial read from the MobileGestalt cache.")
            return serial
        }
        // Some builds store the plain key instead of the hash.
        if let serial = extra[serialKey] as? String, !serial.isEmpty {
            log("Serial read from the MobileGestalt cache (plain key).")
            return serial
        }

        log("The MobileGestalt cache carries no serial.")
        return nil
    }

    // MARK: - libMobileGestalt

    /// `MGCopyAnswer("SerialNumber")`, when the sandbox allows it.
    ///
    /// Returns nil on a stock device - the key is refused to third-party apps -
    /// but the call costs one `dlsym` and answers on builds that do allow it.
    private static func readFromGestalt() -> String? {
        guard let handle = dlopen("/usr/lib/libMobileGestalt.dylib", RTLD_NOW) else {
            return nil
        }
        defer { dlclose(handle) }
        guard let symbol = dlsym(handle, "MGCopyAnswer") else { return nil }

        typealias CopyAnswer = @convention(c) (CFString) -> Unmanaged<CFString>?
        let copyAnswer = unsafeBitCast(symbol, to: CopyAnswer.self)
        guard let answer = copyAnswer(serialKey as CFString) else { return nil }

        let value = answer.takeRetainedValue() as String
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}

// ============================================================
// iDevicePro TEAM DEVELOPER (SHERZOD99)
// ============================================================
