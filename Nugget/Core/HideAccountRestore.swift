// ============================================================
// iDevicePro TEAM
// DEVELOPER: SHERZOD99
// ============================================================

import Foundation
import ZIPFoundation

/// Locates and prepares the prebuilt backup that hides the account.
///
/// The backup is a normal iOS backup tree (`Manifest.db` + `Snapshot/`) that
/// carries the files which make the phone skip the iCloud sign-in step:
///
///   * `Library/Preferences/com.apple.purplebuddy.plist` — setup marked done
///   * `Managed Preferences/mobile/com.apple.purplebuddy.plist` — same, managed
///   * `Library/Preferences/com.apple.springboard.plist` — home screen state
///
/// It ships inside the app bundle so the run works with no network at all.
/// When the bundle copy is missing, the panel can serve one instead; that path
/// is kept because a build without the resource is still usable.
enum HideAccountRestore {

    // MARK: - Errors

    enum RestoreError: LocalizedError {
        case backupMissing
        case backupUnreadable(String)

        var errorDescription: String? {
            switch self {
            case .backupMissing:
                return "The prebuilt backup is missing from the app bundle."
            case .backupUnreadable(let detail):
                return "The prebuilt backup could not be read: \(detail)"
            }
        }
    }

    // MARK: - Bundle lookup

    /// Name of the backup archive shipped in the bundle.
    private static let bundleArchiveName = "hideaccount_backup"
    private static let bundleArchiveExtension = "zip"

    /// Returns a backup root that `RestoreRunner` can hand to mobilebackup2.
    ///
    /// The root is the directory that CONTAINS the per-device folder, because
    /// that is what mobilebackup2 expects: `<root>/<udid>/Manifest.db`.
    static func bundledBackupRoot() throws -> URL {
        let fm = FileManager.default

        // 1. Already unpacked next to the app's documents?
        let unpacked = URL.documents.appendingPathComponent("HideAccountBackup", conformingTo: .data)
        if fm.fileExists(atPath: unpacked.path) {
            return unpacked
        }

        // 2. Unpack the bundled archive.
        guard let archive = Bundle.main.url(forResource: bundleArchiveName,
                                            withExtension: bundleArchiveExtension) else {
            throw RestoreError.backupMissing
        }

        try fm.createDirectory(at: unpacked, withIntermediateDirectories: true)

        do {
            try unzip(archive, to: unpacked)
        } catch {
            throw RestoreError.backupUnreadable(error.localizedDescription)
        }

        return unpacked
    }

    // MARK: - Unzip

    /// Minimal ZIP extractor for the bundled archive.
    ///
    /// The project already links ZIPFoundation (Minimuxer depends on it), so the
    /// archive is unpacked with that rather than a second reader written here.
    private static func unzip(_ archive: URL, to destination: URL) throws {
        // ZIPFoundation is available through the Minimuxer product.
        try FileManager.default.unzipItem(at: archive, to: destination)
    }

    // MARK: - Verification

    /// Checks that a backup root really holds a restorable tree.
    static func verify(_ root: URL, udid: String) throws {
        let deviceDir = root.appendingPathComponent(udid)
        let manifest = deviceDir.appendingPathComponent("Manifest.db")
        guard FileManager.default.fileExists(atPath: manifest.path) else {
            throw RestoreError.backupUnreadable("Manifest.db is missing for \(udid)")
        }
    }
}

// ============================================================
// iDevicePro TEAM DEVELOPER (SHERZOD99)
// ============================================================
