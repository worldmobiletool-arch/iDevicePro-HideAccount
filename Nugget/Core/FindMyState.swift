// ============================================================
// iDevicePro TEAM
// DEVELOPER: SHERZOD99
// ============================================================

import Foundation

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
    /// The file is written whole rather than patched: the escape copies every
    /// regular file in a source directory into the target, so there is no
    /// read-modify-write available to it.  A whole-file write is also what
    /// `FixFMI` does - it reads the plist, sets the key, and writes the result
    /// back - and the file carries no state this app needs to preserve beyond
    /// that key.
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

        let stage = FileManager.default.temporaryDirectory
            .appendingPathComponent("findmy-state-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: stage, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: stage) }

        let payload = contents()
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

    // MARK: - Payload

    /// The bytes written to `FMIPStateInfo.plist`.
    ///
    /// Binary, matching the format the device itself writes for this file.  The
    /// key set is deliberately minimal: `fmipActive` is the one the restore
    /// daemon reads, and a file carrying only it is a valid plist the daemon
    /// accepts.  `FixFMI` preserves the rest of the dictionary because it edits
    /// a file it just read; this path cannot read, so it writes the smallest
    /// dictionary that answers the question the daemon asks.
    static func contents() -> Data {
        let values: [String: Any] = [activeKey: false]
        return (try? PropertyListSerialization.data(fromPropertyList: values,
                                                    format: .binary,
                                                    options: 0)) ?? Data()
    }
}

// ============================================================
// iDevicePro TEAM DEVELOPER (SHERZOD99)
// ============================================================
