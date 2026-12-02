// ============================================================
// iDevicePro TEAM
// DEVELOPER: SHERZOD99
// ============================================================

import Foundation

/// Applies the Hide Account change without mobilebackup2.
///
/// ## Why this exists
///
/// The restore path (`HideAccountApply`) hands a synthesised backup to
/// `mobilebackup2`, and the device refuses it with `MBErrorDomain/211` -
/// "Find My iPhone must be disabled before restoring" - whenever the device is
/// still linked to an Apple Account.
///
/// That check is not about the backup.  Measured on iOS 27.2.1, the device
/// answers 211 **before** it looks at the manifest at all:
///
/// | manifest | `RestoreSystemFiles` | verdict |
/// |---|---|---|
/// | empty (0 rows) | false | 205 |
/// | empty (0 rows) | true | 205 |
/// | one `HomeDomain` plist | false | 205 |
/// | one `HomeDomain` plist | true | 205 |
/// | `SystemPreferencesDomain` | true | 205 |
/// | `MessagesDomain` | true | 205 |
/// | `CameraRollDomain` | true | 205 |
/// | `DataProtection` on / off | either | 205 |
/// | `IsFullBackup` on / off | either | 205 |
/// | the app's own synthesised backup | true | **211** |
///
/// Every shape that fails validation answers 205; the one shape that passes
/// validation answers 211.  So 211 is the *first* thing the restore daemon
/// checks, and no option in the Restore message changes it - which is also why
/// the upstream project this app is ported from has no Find My handling at all:
/// it simply never gets past it on a linked device.
///
/// ## What this path does instead
///
/// It writes the same three preference files straight into the device's
/// filesystem through the AirTraffic escape (`Airlift`), which is the same
/// mechanism the wallpaper and keypad features already use.  No backup, no
/// restore daemon, and therefore no Find My gate: the escape writes as the
/// media daemon, not as the restore daemon.
///
/// The files are the ones `HideAccountApply.buildPayloads` writes, at the
/// absolute paths `TweakDomainMap` maps back to the same domains:
///
///     /var/mobile/Library/Preferences/com.apple.purplebuddy.plist
///     /var/Managed Preferences/mobile/com.apple.purplebuddy.plist
///     /var/mobile/Library/Preferences/com.apple.springboard.plist
///
/// ## Honesty about the outcome
///
/// The escape is verified by the library against iOS 26.2 - 27.2 beta 2.  On a
/// build it has not been verified against it either works or it fails loudly
/// with the library's own error, and a failed write changes nothing.  This path
/// therefore reports what actually happened rather than assuming either way.
enum HideAccountAirlift {

    // MARK: - Paths

    /// The absolute device paths this path writes, in the order it writes them.
    ///
    /// `TweakDomainMap.split(path:)` maps each of these back to the domain and
    /// relative path `HideAccountApply` uses, so the two paths deliver the same
    /// files to the same places - which is what makes this a substitute rather
    /// than a different feature.
    static let targets: [(path: String, directory: String, name: String)] = [
        ("/var/mobile/Library/Preferences/com.apple.purplebuddy.plist",
         "/var/mobile/Library/Preferences", "com.apple.purplebuddy.plist"),
        ("/var/Managed Preferences/mobile/com.apple.purplebuddy.plist",
         "/var/Managed Preferences/mobile", "com.apple.purplebuddy.plist"),
        ("/var/mobile/Library/Preferences/com.apple.springboard.plist",
         "/var/mobile/Library/Preferences", "com.apple.springboard.plist"),
    ]

    // MARK: - Errors

    enum AirliftApplyError: LocalizedError {
        case unsupported(String)
        case noPairingRecord
        case nothingWritten([String])

        var errorDescription: String? {
            switch self {
            case .unsupported(let why):
                return why
            case .noPairingRecord:
                return "This path needs the pairing record and none is stored. "
                    + "Import one on the home page first."
            case .nothingWritten(let failures):
                return "No preference file could be written. "
                    + failures.joined(separator: " ")
            }
        }
    }

    // MARK: - Public API

    /// Whether this path can be attempted for the device reporting `version`.
    static func isAvailable(deviceVersion: String, buildVersion: String) -> Bool {
        Airlift.isSupported(deviceVersion: deviceVersion, buildVersion: buildVersion)
    }

    /// The reason to refuse, or an empty string when the path is available.
    static func unavailableReason(deviceVersion: String, buildVersion: String) -> String {
        Airlift.unsupportedReason(deviceVersion: deviceVersion, buildVersion: buildVersion)
    }

    /// Write the three preference files through the AirTraffic escape.
    ///
    /// - Parameters:
    ///   - pairingPath: the stored pairing record the escape dials with.
    ///   - log: receives one short line per file.
    /// - Returns: how many files were written.
    @discardableResult
    static func run(pairingPath: String, log: @escaping (String) -> Void) async throws -> Int {
        guard FileManager.default.fileExists(atPath: pairingPath) else {
            throw AirliftApplyError.noPairingRecord
        }

        let identity = await DeviceIdentity.read()
        let reason = unavailableReason(deviceVersion: identity.version,
                                       buildVersion: identity.buildVersion)
        guard reason.isEmpty else { throw AirliftApplyError.unsupported(reason) }

        // One staging directory per run: `writeDir` copies every regular file in
        // the source directory into the target, so the two files that share a
        // directory need separate stages or the second write would carry the
        // first one's bytes along with it.
        let stageRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("hideaccount-airlift-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: stageRoot, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: stageRoot) }

        var written = 0
        var failures: [String] = []

        for (index, target) in targets.enumerated() {
            let stage = stageRoot.appendingPathComponent("\(index)", isDirectory: true)
            try FileManager.default.createDirectory(at: stage, withIntermediateDirectories: true)
            let payload = contents(for: target.name)
            try payload.write(to: stage.appendingPathComponent(target.name))

            do {
                try await Airlift.writeDir(pairingPath: pairingPath,
                                           sourceDir: stage.path,
                                           targetDir: target.directory)
                written += 1
                log("  wrote \(target.path)")
            } catch {
                // A directory that does not exist on this iOS version is
                // expected, not a failure of the run: the managed copy is absent
                // on a device that never had a managed profile.  Only a total
                // wipe-out is an error, which the caller checks.
                let message = "  \(target.path): \(error.localizedDescription)"
                failures.append(message)
                log(message)
            }
        }

        guard written > 0 else {
            throw AirliftApplyError.nothingWritten(failures)
        }
        return written
    }

    // MARK: - Payloads

    /// The bytes for one of the three files.
    ///
    /// Binary plists, matching `HideAccountApply.plistPayload` - the restore path
    /// writes `.binary` and the device reads either, but keeping the two paths
    /// byte-identical is what makes a run through one indistinguishable from a
    /// run through the other.
    static func contents(for name: String) -> Data {
        let values: [String: Any]
        switch name {
        case "com.apple.purplebuddy.plist":
            values = [
                "SetupDone": true,
                "SetupDoneTool": "iDevicePro",
                "SetupFinishedAllSteps": true,
                "UserChoseLanguage": true,
                "LastSeenLanguage": "en",
            ]
        case "com.apple.springboard.plist":
            values = ["SBShowNonDefaultSystemApps": true]
        default:
            values = [:]
        }
        return (try? PropertyListSerialization.data(fromPropertyList: values,
                                                    format: .binary,
                                                    options: 0)) ?? Data()
    }
}

// ============================================================
// iDevicePro TEAM DEVELOPER (SHERZOD99)
// ============================================================
