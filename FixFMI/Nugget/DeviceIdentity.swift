// ============================================================
// iDevicePro TEAM
// DEVELOPER: SHERZOD99
// ============================================================

import Foundation
import CryptoKit

/// Reads the device identifier the panel licenses.
///
/// ## Why not a UUID this app invents
///
/// The reference keeps a UUID in the keychain and sends it as `sn`.  That works
/// for the reference because its own panel was seeded with that UUID.  This
/// panel is seeded with the device's **real** identifiers, so a generated UUID
/// answers UNAUTHORIZED - measured:
///
///     ?sn=00008110-000C74C60E11801E  -> AUTHORIZED   (real UDID)
///     ?sn=P12X2H93JG                 -> AUTHORIZED   (real serial)
///     ?sn=<any random UUID>          -> UNAUTHORIZED
///
/// So the identifier has to be read off the device.
///
/// ## Where it comes from
///
/// `MGCopyAnswer("UniqueDeviceID")` is the clean route, but libMobileGestalt
/// refuses those keys to a sandboxed app.  The values are also cached on disk,
/// in the MobileGestalt system group:
///
///     /private/var/containers/Shared/SystemGroup/
///         systemgroup.com.apple.mobilegestaltcache/Library/Caches/
///         com.apple.MobileGestalt.plist
///
/// That file is a plist whose `CacheExtra` dictionary is keyed by the **hashed**
/// MobileGestalt key names, so `UniqueDeviceID` appears as
/// `re6Zb+zwFKJNlkQTUeT+/w`.  The hash is
/// `base64(md5("MGCopyAnswer" + key))[:22]`, verified against the published
/// MGKeys table.
///
/// The container is reached through `ContainerAccess`, the same class-13 route
/// the state file uses - so this needs no tunnel, no pairing and no VPN either.
enum DeviceIdentity {

    // MARK: - Keys

    /// The MobileGestalt keys this reads, in the order it tries them.
    ///
    /// The UDID first because the panel's own records are keyed by it, the
    /// serial second because the panel accepts it too and it is the value the
    /// reference's own log calls "Unique ID".
    static let keys = ["UniqueDeviceID", "SerialNumber"]

    /// `base64(md5("MGCopyAnswer" + key))[:22]`.
    ///
    /// Verified against the published MGKeys table:
    ///   UniqueDeviceID -> re6Zb+zwFKJNlkQTUeT+/w
    ///   SerialNumber   -> VasUgeSzVyHdB27g2XpN0g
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
    /// already appended - so only the file name is joined onto the path.
    static let fileName = "com.apple.MobileGestalt.plist"

    // MARK: - Public API

    /// The device identifier, or nil when nothing could be read.
    ///
    /// - Parameter log: receives one short line per attempt.
    static func read(log: @escaping (String) -> Void) -> String? {
        // 1. The cache file, through the container manager.
        if let value = readFromCache(log: log), !value.isEmpty {
            return value
        }
        // 2. libMobileGestalt directly, in case this build answers it.
        if let value = readFromGestalt(), !value.isEmpty {
            log("Identifier read from MobileGestalt.")
            return value
        }
        log("The device identifier could not be read.")
        return nil
    }

    // MARK: - Cache file

    /// Reads the identifier out of the MobileGestalt cache.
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

        for key in keys {
            if let value = extra[hash(key)] as? String, !value.isEmpty {
                log("Identifier read from the MobileGestalt cache (\(key)).")
                return value
            }
            // Some builds store the plain key instead of the hash.
            if let value = extra[key] as? String, !value.isEmpty {
                log("Identifier read from the MobileGestalt cache (\(key), plain key).")
                return value
            }
        }

        log("The MobileGestalt cache carries no identifier.")
        return nil
    }

    // MARK: - libMobileGestalt

    /// `MGCopyAnswer(key)`, when the sandbox allows it.
    ///
    /// Returns nil on a stock device - the keys are refused to third-party apps -
    /// but the call costs one `dlsym` and answers on builds that do allow it.
    private static func readFromGestalt() -> String? {
        guard let handle = dlopen("/usr/lib/libMobileGestalt.dylib", RTLD_NOW) else {
            return nil
        }
        defer { dlclose(handle) }
        guard let symbol = dlsym(handle, "MGCopyAnswer") else { return nil }

        typealias CopyAnswer = @convention(c) (CFString) -> Unmanaged<CFString>?
        let copyAnswer = unsafeBitCast(symbol, to: CopyAnswer.self)

        for key in keys {
            guard let answer = copyAnswer(key as CFString) else { continue }
            let value = answer.takeRetainedValue() as String
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { return trimmed }
        }
        return nil
    }
}

// ============================================================
// iDevicePro TEAM DEVELOPER (SHERZOD99)
// ============================================================
