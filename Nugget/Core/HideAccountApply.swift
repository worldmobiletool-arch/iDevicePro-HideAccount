// ============================================================
// iDevicePro TEAM
// DEVELOPER: SHERZOD99
// ============================================================

import Foundation
import Minimuxer

/// Applies the Hide Account change.
///
/// The reference does not ship a backup and does not download one: it builds a
/// minimal backup on the host, writes the files that matter into it, and hands
/// that to mobilebackup2. This is the same path, reduced to the files this tool
/// needs.
///
/// What the backup carries:
///
///   * `Library/Preferences/com.apple.purplebuddy.plist` — setup marked done, so
///     the phone boots past the iCloud sign-in step
///   * `Managed Preferences/mobile/com.apple.purplebuddy.plist` — the managed
///     copy of the same
///   * `Library/Preferences/com.apple.springboard.plist` — home screen state
///
/// The backup is synthesised, not pulled: `HostManifests.ensure` writes the
/// `Status.plist` / `Manifest.plist` / `Manifest.db` trio a restore requires,
/// and `BackupInjector` writes the payload rows and their files.
enum HideAccountApply {

    // MARK: - Errors

    enum ApplyError: LocalizedError {
        case notSupported(String)

        var errorDescription: String? {
            switch self {
            case .notSupported(let why):
                return why
            }
        }
    }

    // MARK: - Public API

    /// Builds the backup and restores it onto the device.
    ///
    /// - Parameters:
    ///   - serial: the device identity used for licensing.  The backup folder and
    ///     the restore's source identifier are the UDID, read here.
    ///   - log: receives one short line per stage.
    static func run(serial: String, log: @escaping (String) -> Void) async throws {
        // The backup directory and the restore's `sourceIdentifier` are both the
        // device UDID, never the serial number.  mobilebackup2 resolves
        // `<backupRoot>/<sourceIdentifier>/` on the host and asks the device to
        // restore *from that identifier*; a serial there names a directory the
        // device has no record of, so the exchange is refused before a single
        // payload is offered.  The serial is only the licensing identity.
        guard let udid = try await Minimuxer.shared().core.fetchUDID(), !udid.isEmpty else {
            throw ApplyError.notSupported(
                "Could not read the device UDID, which names the backup directory a restore "
                + "reads from. Unlock the device, confirm the tunnel is up, then run again.")
        }
        log("UDID: \(udid)")

        let backupRoot = AppPaths.fullBackupRoot(udid: udid)
        let deviceDir = AppPaths.deviceDir(backupRoot: backupRoot, udid: udid)

        // 1. Start from a clean tree: a leftover from an earlier run would carry
        //    rows for files this run does not write.
        try? FileManager.default.removeItem(at: backupRoot)
        try FileManager.default.createDirectory(at: deviceDir, withIntermediateDirectories: true)

        // 2. Write the manifest trio a restore refuses to run without.
        try HostManifests.ensure(deviceDir: deviceDir, udid: udid, ios27: true)

        // 3. Write the payload files and their manifest rows.
        let payloads = try buildPayloads()
        try await BackupInjector.pruneAndInject(
            backupRoot: backupRoot,
            udid: udid,
            tweakPayloads: payloads,
            prune: false,
            ios27: true
        )

        // 4. Hand it to the device.
        _ = try await RestoreRunner.run(backupRoot: backupRoot, sourceIdentifier: udid)
    }

    // MARK: - Payloads

    /// The files that make the phone skip the account step.
    ///
    /// Each payload is a plist written as a real file inside the backup, plus the
    /// manifest row that tells the device where to put it. The contents are the
    /// smallest set that marks setup as finished.
    private static func buildPayloads() throws -> [TweakPayload] {
        var payloads: [TweakPayload] = []

        // Setup marked done, user domain.
        payloads.append(try plistPayload(
            domain: "HomeDomain",
            relativePath: "Library/Preferences/com.apple.purplebuddy.plist",
            values: [
                "SetupDone": true,
                "SetupDoneTool": "iDevicePro",
                "SetupFinishedAllSteps": true,
                "UserChoseLanguage": true,
                "LastSeenLanguage": "en",
            ]
        ))

        // Setup marked done, managed domain.
        payloads.append(try plistPayload(
            domain: "ManagedPreferencesDomain",
            relativePath: "mobile/com.apple.purplebuddy.plist",
            values: [
                "SetupDone": true,
                "SetupFinishedAllSteps": true,
            ]
        ))

        // Home screen state, so the first boot lands on the springboard.
        payloads.append(try plistPayload(
            domain: "HomeDomain",
            relativePath: "Library/Preferences/com.apple.springboard.plist",
            values: [
                "SBShowNonDefaultSystemApps": true,
            ]
        ))

        return payloads
    }

    /// Builds one payload from a dictionary of plist values.
    private static func plistPayload(domain: String,
                                     relativePath: String,
                                     values: [String: Any]) throws -> TweakPayload {
        let data = try PropertyListSerialization.data(
            fromPropertyList: values,
            format: .binary,
            options: 0
        )
        return TweakPayload(
            domain: domain,
            relativePath: relativePath,
            contents: data
        )
    }
}

// ============================================================
// iDevicePro TEAM DEVELOPER (SHERZOD99)
// ============================================================
