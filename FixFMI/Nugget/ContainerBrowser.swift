// ============================================================
// iDevicePro TEAM
// DEVELOPER: SHERZOD99
// ============================================================

import Foundation

/// The file operations the browser needs, reached through the container manager.
///
/// ## Where this comes from
///
/// The reference binary (`FixFMI`, `com.kamui.escape`, `BQTool`) exports these
/// C functions, and each one is a thin wrapper over `FileManager` or the POSIX
/// calls after `BQEscape` has extended the sandbox:
///
///     BQContainerRoots   the seven roots
///     BQListContainers   the entries of a root
///     BQListPath         the entries of a directory
///     BQReadPath         a file's bytes
///     BQWritePath        write a file
///     BQDeletePath       remove a file or directory
///     BQStatPath         size and type
///     BQCheckAccess      whether a path is readable
///     BQDocuments        the app's own Documents
///
/// Its entry dictionaries carry these keys, also read out of `__cfstring`:
///
///     name    the file name
///     rel     the path relative to the container
///     dir     whether it is a directory
///     isDir   the same, as a bool
///     size    the size in bytes
///
/// and its list rows show `Empty` for an empty directory, `Directory` for a
/// directory, and a byte count for a file.
enum ContainerBrowser {

    // MARK: - Entry

    /// One row in a listing.
    struct Entry: Identifiable, Hashable {
        let name: String
        /// The path relative to the container root.
        let rel: String
        let isDirectory: Bool
        let size: Int64

        var id: String { rel }

        /// The subtitle the reference shows under the name.
        var detail: String {
            if isDirectory { return "Directory" }
            return ByteCountFormatter.string(fromByteCount: size, countStyle: .file)
        }
    }

    // MARK: - Errors

    enum BrowserError: LocalizedError {
        case escapeFailed(String)
        case listFailed(String)
        case readFailed(String)
        case writeFailed(String)
        case deleteFailed(String)

        var errorDescription: String? {
            switch self {
            case .escapeFailed(let detail):
                return "escape failed: \(detail)"
            case .listFailed(let detail):
                return "list failed: \(detail)"
            case .readFailed(let detail):
                return "read failed: \(detail)"
            case .writeFailed(let detail):
                return "write failed: \(detail)"
            case .deleteFailed(let detail):
                return "delete failed: \(detail)"
            }
        }
    }

    // MARK: - Roots

    /// The entries of a root, i.e. the containers inside it.
    ///
    /// The reference reads each container's
    /// `.com.apple.mobile_container_manager.metadata.plist` for its
    /// `MCMMetadataIdentifier`, and shows that as the row title; a container
    /// without one is shown by its directory name.
    static func listContainers(root: ContainerRoots.Root,
                               log: @escaping (String) -> Void) throws -> [Entry] {
        let fm = FileManager.default
        let names: [String]
        do {
            names = try fm.contentsOfDirectory(atPath: root.path)
        } catch {
            throw BrowserError.listFailed("\(root.path): \(error.localizedDescription)")
        }

        var entries: [Entry] = []
        for name in names.sorted() {
            let full = root.path + "/" + name
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: full, isDirectory: &isDir) else { continue }

            let display = isDir.boolValue ? containerIdentifier(at: full) ?? name : name
            let size = isDir.boolValue ? 0 : fileSize(full)
            entries.append(Entry(name: display, rel: name, isDirectory: isDir.boolValue, size: size))
        }
        log("\(root.title): \(entries.count) entr\(entries.count == 1 ? "y" : "ies")")
        return entries
    }

    /// The entries of a directory inside a container.
    static func listPath(_ path: String) throws -> [Entry] {
        let fm = FileManager.default
        let names: [String]
        do {
            names = try fm.contentsOfDirectory(atPath: path)
        } catch {
            throw BrowserError.listFailed("\(path): \(error.localizedDescription)")
        }

        var entries: [Entry] = []
        for name in names.sorted() {
            let full = path + "/" + name
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: full, isDirectory: &isDir) else { continue }
            let size = isDir.boolValue ? 0 : fileSize(full)
            entries.append(Entry(name: name, rel: name, isDirectory: isDir.boolValue, size: size))
        }
        return entries
    }

    // MARK: - Files

    /// A file's bytes.
    static func read(_ path: String) throws -> Data {
        do {
            return try Data(contentsOf: URL(fileURLWithPath: path))
        } catch {
            throw BrowserError.readFailed("\(path): \(error.localizedDescription)")
        }
    }

    /// Write bytes over a file.
    static func write(_ data: Data, to path: String) throws {
        do {
            try data.write(to: URL(fileURLWithPath: path), options: .atomic)
        } catch {
            throw BrowserError.writeFailed("\(path): \(error.localizedDescription)")
        }
    }

    /// Remove a file or a directory.
    static func delete(_ path: String) throws {
        do {
            try FileManager.default.removeItem(atPath: path)
        } catch {
            throw BrowserError.deleteFailed("\(path): \(error.localizedDescription)")
        }
    }

    /// Whether a path can be opened for reading.
    static func checkAccess(_ path: String) -> Bool {
        FileManager.default.isReadableFile(atPath: path)
    }

    // MARK: - Helpers

    /// The container's own identifier, from its metadata plist.
    ///
    /// The reference reads `MCMMetadataIdentifier` out of
    /// `.com.apple.mobile_container_manager.metadata.plist`; a container without
    /// one answers nil and the caller falls back to the directory name.
    static func containerIdentifier(at path: String) -> String? {
        let metadata = path + "/.com.apple.mobile_container_manager.metadata.plist"
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: metadata)),
              let plist = try? PropertyListSerialization.propertyList(
                from: data, options: [], format: nil) as? [String: Any] else {
            return nil
        }
        return plist["MCMMetadataIdentifier"] as? String
    }

    /// A file's size, or 0 when it cannot be read.
    static func fileSize(_ path: String) -> Int64 {
        let attributes = try? FileManager.default.attributesOfItem(atPath: path)
        return (attributes?[.size] as? NSNumber)?.int64Value ?? 0
    }

    /// The app's own Documents directory.
    static var documents: String {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].path
    }
}

// ============================================================
// iDevicePro TEAM DEVELOPER (SHERZOD99)
// ============================================================
