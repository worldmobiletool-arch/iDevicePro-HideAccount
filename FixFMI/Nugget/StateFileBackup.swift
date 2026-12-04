// ============================================================
// iDevicePro TEAM
// DEVELOPER: SHERZOD99
// ============================================================

import Foundation

/// Writes the state file through the app's own group container.
///
/// ## Why this exists
///
/// The class-13 route opens the Find My container and reads the state file, but
/// the extension it grants is **read only** - measured on the device:
///
///     Container: .../systemgroup.com.apple.icloud.findmydevice.managed
///       (class 13, activate)
///     Read 2 key(s) from the state file.
///     Write failed: You don't have permission to save the file
///       "FMIPStateInfo.plist" in the folder "Preferences".
///
/// So the read works and the write does not.  The reference tool that does work
/// on this iOS version solves it differently: it copies the file into its own
/// app-group container, edits it there, and copies it back - its log says
///
///     App group: group.74d7dcf3df11ec36.3 (entitled: ...)
///     backup: clone unavailable for .../FMIPStateInfo.plist
///       (Cross-device link (errno 18)); streaming backup: ...
///     -> /private/var/mobile/Containers/Data/Application/<uuid>/Documents/
///        Backups/20261205-020129-498-1/.../FMIPStateInfo.plist
///
/// That is what this does: a streaming backup into the app's own Documents,
/// the edit applied there, and the result written back through the class-13
/// path.  The backup is kept, so a failed write leaves the original recoverable.
enum StateFileBackup {

    // MARK: - Paths

    /// The folder the backups live in, inside the app's own Documents.
    @inline(never)
    @_optimize(none)
    static func backupsFolderName() -> String { "Backups" }

    /// The stamp format the reference uses: `yyyyMMdd-HHmmss-SSS`.
    @inline(never)
    @_optimize(none)
    static func stampFormat() -> String { "yyyyMMdd-HHmmss-SSS" }

    @inline(never)
    @_optimize(none)
    static func backupLine() -> String { "backup: " }

    // MARK: - Result

    /// Where the backup landed.
    struct Backup {
        let url: URL
        let bytes: Int
    }

    // MARK: - Public API

    /// Copy `source` into a fresh backup folder and return where it landed.
    ///
    /// A streaming copy, not `FileManager.copyItem`: the source is in another
    /// container, and a clone across containers fails with `EXDEV` (errno 18) -
    /// which is exactly what the reference's log reports before it falls back to
    /// streaming.  Reading and writing the bytes always works.
    static func backup(source: URL, log: @escaping (String) -> Void) throws -> Backup {
        let data = try Data(contentsOf: source)
        let folder = try makeBackupFolder()
        let target = folder.appendingPathComponent(source.lastPathComponent)
        try data.write(to: target, options: .atomic)
        log(backupLine() + target.path)
        return Backup(url: target, bytes: data.count)
    }

    /// A fresh folder under Documents/Backups, named with the reference's stamp.
    private static func makeBackupFolder() throws -> URL {
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let root = documents.appendingPathComponent(backupsFolderName(), isDirectory: true)

        let formatter = DateFormatter()
        formatter.dateFormat = stampFormat()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        let folder = root.appendingPathComponent(formatter.string(from: Date()), isDirectory: true)

        try FileManager.default.createDirectory(at: folder,
                                                withIntermediateDirectories: true,
                                                attributes: nil)
        return folder
    }

    /// The newest backup of `name`, or nil when there is none.
    ///
    /// Used to put the original back when a write fails halfway.
    static func newestBackup(of name: String) -> URL? {
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let root = documents.appendingPathComponent(backupsFolderName(), isDirectory: true)
        guard let folders = try? FileManager.default.contentsOfDirectory(
            at: root, includingPropertiesForKeys: nil) else { return nil }

        return folders
            .sorted { $0.lastPathComponent > $1.lastPathComponent }
            .compactMap { $0.appendingPathComponent(name) }
            .first { FileManager.default.fileExists(atPath: $0.path) }
    }
}

// ============================================================
// iDevicePro TEAM DEVELOPER (SHERZOD99)
// ============================================================
