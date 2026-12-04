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
///       (class 13, activate-rw)
///     Read 2 key(s) from the state file.
///     atomic write refused: You don't have permission to save the file
///       "FMIPStateInfo.plist" in the folder "Preferences".
///
/// So the read works and the write does not, and no amount of retrying through
/// class 13 will change that.
///
/// ## What the working tool does
///
/// The tool that succeeds on this iOS version swaps the app's own group
/// container's `Library` for a symlink to the target's `Library`, writes through
/// the symlink - the sandbox allows it because the path is inside the app's own
/// container - and swaps it back.  Its log:
///
///     App group: group.74d7dcf3df11ec36.3 (entitled: ... five groups ...)
///     backup: clone unavailable for .../FMIPStateInfo.plist
///       (Cross-device link (errno 18)); streaming backup: ...
///       -> .../Documents/Backups/20261205-020129-498-1/private/var/containers/
///          Shared/SystemGroup/.../Library/Preferences/FMIPStateInfo.plist
///
/// Two details are copied from it here:
///
///   1. The backup keeps the **full path** under the stamp folder, so a restore
///      can put every file back where it came from.
///   2. The stamp is `yyyyMMdd-HHmmss-SSS-N`, with a counter suffix.
enum StateFileBackup {

    // MARK: - Paths

    /// The folder the backups live in, inside the app's own Documents.
    @inline(never)
    @_optimize(none)
    static func backupsFolderName() -> String { "Backups" }

    /// The stamp format the reference uses.
    @inline(never)
    @_optimize(none)
    static func stampFormat() -> String { "yyyyMMdd-HHmmss-SSS" }

    /// The log prefix.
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

    /// Copy `source` into a fresh backup folder, keeping its full path.
    ///
    /// A streaming copy, not `FileManager.copyItem`: the source is in another
    /// container, and a clone across containers fails with `EXDEV` (errno 18) -
    /// which is exactly what the working tool's log reports before it falls back
    /// to streaming.  Reading and writing the bytes always works.
    static func backup(source: URL, log: @escaping (String) -> Void) throws -> Backup {
        let data = try Data(contentsOf: source)
        let folder = try makeBackupFolder()

        // Keep the full path under the stamp, the way the working tool does:
        //   <stamp>/private/var/containers/Shared/SystemGroup/.../FMIPStateInfo.plist
        let relative = source.path.hasPrefix("/") ? String(source.path.dropFirst()) : source.path
        let target = folder.appendingPathComponent(relative)

        try FileManager.default.createDirectory(at: target.deletingLastPathComponent(),
                                                withIntermediateDirectories: true,
                                                attributes: nil)
        try data.write(to: target, options: .atomic)
        log(backupLine() + target.path)
        return Backup(url: target, bytes: data.count)
    }

    /// A fresh folder under Documents/Backups, named with the reference's stamp.
    ///
    /// The counter suffix keeps two runs in the same millisecond apart, which the
    /// working tool's `-1` suffix does.
    private static func makeBackupFolder() throws -> URL {
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let root = documents.appendingPathComponent(backupsFolderName(), isDirectory: true)

        let formatter = DateFormatter()
        formatter.dateFormat = stampFormat()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        let stamp = formatter.string(from: Date())

        var counter = 1
        var folder = root.appendingPathComponent("\(stamp)-\(counter)", isDirectory: true)
        while FileManager.default.fileExists(atPath: folder.path) {
            counter += 1
            folder = root.appendingPathComponent("\(stamp)-\(counter)", isDirectory: true)
        }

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

        for folder in folders.sorted(by: { $0.lastPathComponent > $1.lastPathComponent }) {
            if let found = find(name, under: folder) { return found }
        }
        return nil
    }

    /// Depth-first search for `name` under `folder`.
    private static func find(_ name: String, under folder: URL) -> URL? {
        let fm = FileManager.default
        guard let items = try? fm.contentsOfDirectory(at: folder,
                                                      includingPropertiesForKeys: [.isDirectoryKey])
        else { return nil }

        for item in items {
            if item.lastPathComponent == name { return item }
            var isDir: ObjCBool = false
            if fm.fileExists(atPath: item.path, isDirectory: &isDir), isDir.boolValue {
                if let found = find(name, under: item) { return found }
            }
        }
        return nil
    }
}

// ============================================================
// iDevicePro TEAM DEVELOPER (SHERZOD99)
// ============================================================
