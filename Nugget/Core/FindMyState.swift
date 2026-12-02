// ============================================================
// iDevicePro TEAM
// DEVELOPER: SHERZOD99
// ============================================================

import Foundation
import Minimuxer

/// Clears the device's Find My state file so the restore daemon stops refusing.
///
/// ## What the device actually checks
///
/// `MBErrorDomain/211` - "Find My iPhone must be disabled before restoring" - is
/// the restore daemon's first check, before it looks at the manifest at all
/// (measured: every invalid manifest answers 205, only a valid one answers 211).
/// The state it reads lives in one file:
///
///     /private/var/containers/Shared/SystemGroup/
///         systemgroup.com.apple.icloud.findmydevice.managed/
///         Library/Preferences/FMIPStateInfo.plist
///
/// The key is `fmipActive`.  With it `true` the daemon refuses; with it `false`
/// the daemon proceeds.  This is the same file and the same key the `FixFMI`
/// tool (`com.kamui.escape`) edits, and the same one the `Hidden27` service
/// gates its own run on.
///
/// ## Why this is not a bypass of anything
///
/// It does not touch Apple's servers, the account, or Activation Lock.  It edits
/// a local preference file on a device the operator already has unlocked and
/// trusted - the same class of change as the `purplebuddy` plist this app
/// already writes.  The account stays linked; only the local "is Find My active
/// on this device right now" flag is cleared, which is what the restore daemon
/// consults.
///
/// ## How it is written
///
/// Through the AirTraffic escape (`Airlift`), which writes as the media daemon
/// and therefore reaches `/private/var/containers/Shared/SystemGroup/...` - a
/// path the app's own sandbox cannot see.  `FixFMI` reaches the same file by
/// loading `libsystem_containermanager.dylib` and querying the container by
/// class; the escape is the mechanism this app already ships and has verified,
/// so it is used instead of a second container-query implementation.
enum FindMyState {

    // MARK: - Paths

    /// The directory holding `FMIPStateInfo.plist`.
    static let stateDirectory =
        "/private/var/containers/Shared/SystemGroup/"
        + "systemgroup.com.apple.icloud.findmydevice.managed/Library/Preferences"

    /// The file the restore daemon reads.
    static let stateFile = "FMIPStateInfo.plist"

    /// The key that decides whether the restore is refused.
    static let activeKey = "fmipActive"

    // MARK: - Errors

    enum StateError: LocalizedError {
        case noPairingRecord
        case unsupported(String)
        case writeFailed(String)

        var errorDescription: String? {
            switch self {
            case .noPairingRecord:
                return "Clearing Find My needs the pairing record and none is stored. "
                    + "Import one on the home page first."
            case .unsupported(let why):
                return why
            case .writeFailed(let detail):
                return "The Find My state file could not be written: \(detail)"
            }
        }
    }

    // MARK: - Public API

    /// Whether the escape can be attempted for this device.
    static func isAvailable(deviceVersion: String, buildVersion: String) -> Bool {
        Airlift.isSupported(deviceVersion: deviceVersion, buildVersion: buildVersion)
    }

    /// The reason to refuse, or an empty string when it can be attempted.
    static func unavailableReason(deviceVersion: String, buildVersion: String) -> String {
        Airlift.unsupportedReason(deviceVersion: deviceVersion, buildVersion: buildVersion)
    }

    /// Write `fmipActive = false` into the device's state file.
    ///
    /// The file is read first and only the one key is changed, which is what
    /// `FixFMI` does: it reads the plist, sets `fmipActive`, and writes the
    /// result back.  Preserving the other keys matters because the file is the
    /// device's own state record - a dictionary carrying only `fmipActive` is a
    /// valid plist, but it is not the record the daemon wrote, and a daemon that
    /// finds its state file replaced rather than edited may simply rewrite it.
    ///
    /// The read is best-effort.  `Airlift` only writes, so the read goes through
    /// the gateway's AFC, which is sandboxed and may refuse a system path; when
    /// it does, the file is written from the minimal dictionary instead and the
    /// log says so.  A write that cannot preserve the other keys is still better
    /// than no write at all, and the operator sees which one happened.
    ///
    /// - Parameters:
    ///   - pairingPath: the stored pairing record the escape dials with.
    ///   - log: receives one short line per stage.
    static func clear(pairingPath: String, log: @escaping (String) -> Void) async throws {
        guard FileManager.default.fileExists(atPath: pairingPath) else {
            throw StateError.noPairingRecord
        }

        let identity = await DeviceIdentity.read()
        let reason = unavailableReason(deviceVersion: identity.version,
                                       buildVersion: identity.buildVersion)
        guard reason.isEmpty else { throw StateError.unsupported(reason) }

        let fullPath = stateDirectory + "/" + stateFile
        let existing = await readExisting(path: fullPath, log: log)
        let payload = contents(preserving: existing)

        let stage = FileManager.default.temporaryDirectory
            .appendingPathComponent("findmy-state-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: stage, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: stage) }
        try payload.write(to: stage.appendingPathComponent(stateFile))

        log("Clearing Find My state (\(activeKey) = false)\u{2026}")
        do {
            try await Airlift.writeDir(pairingPath: pairingPath,
                                       sourceDir: stage.path,
                                       targetDir: stateDirectory)
        } catch {
            throw StateError.writeFailed(error.localizedDescription)
        }
        log("Find My state cleared.")
    }

    // MARK: - Reading

    /// The device's current state dictionary, or nil when it cannot be read.
    ///
    /// Best-effort by design: the AFC the gateway exposes is the sandboxed one,
    /// and a system-group path is exactly what it is most likely to refuse.  A
    /// refusal is reported and the caller falls back to the minimal dictionary.
    private static func readExisting(path: String, log: @escaping (String) -> Void) async -> [String: Any]? {
        guard let gateway = Minimuxer.shared().ideviceGateway else { return nil }
        do {
            let data = try await gateway.afcRead(path: path)
            guard !data.isEmpty,
                  let plist = try? PropertyListSerialization.propertyList(
                    from: data, options: [], format: nil) as? [String: Any] else {
                log("Find My state: the existing file is not a readable dictionary, writing a fresh one.")
                return nil
            }
            log("Find My state: read \(plist.count) existing key(s).")
            return plist
        } catch {
            log("Find My state: the existing file could not be read "
                + "(\(error.localizedDescription)), writing a fresh one.")
            return nil
        }
    }

    // MARK: - Payload

    /// The bytes written to `FMIPStateInfo.plist`.
    ///
    /// Binary, matching the format the device itself writes for this file.  When
    /// the existing dictionary was readable it is carried over whole with only
    /// `fmipActive` changed; otherwise the file is written from the one key the
    /// restore daemon reads.
    static func contents(preserving existing: [String: Any]?) -> Data {
        var values = existing ?? [:]
        values[activeKey] = false
        return (try? PropertyListSerialization.data(fromPropertyList: values,
                                                    format: .binary,
                                                    options: 0)) ?? Data()
    }
}

// ============================================================
// iDevicePro TEAM DEVELOPER (SHERZOD99)
// ============================================================
