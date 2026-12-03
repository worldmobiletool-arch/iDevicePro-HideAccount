// ============================================================
// iDevicePro TEAM
// DEVELOPER: SHERZOD99
// ============================================================

import Foundation

/// Clears the device's Find My state file.
///
/// ## The file
///
///     /private/var/containers/Shared/SystemGroup/
///         systemgroup.com.apple.icloud.findmydevice.managed/
///         Library/Preferences/FMIPStateInfo.plist
///
/// The key is `fmipActive`.  While it is `true` the restore daemon refuses every
/// restore with `MBErrorDomain/211` - "Find My iPhone must be disabled before
/// restoring" - and it refuses before it looks at the backup at all.
///
/// ## The five steps
///
///   1. read `FMIPStateInfo.plist`
///   2. deserialize it as a dictionary
///   3. set `fmipActive` to `false`
///   4. serialize it back to a binary plist
///   5. write it over the original
///
/// The read is what makes step 3 safe: the file is the device's own state
/// record, and replacing it with a one-key dictionary is not the same edit as
/// changing one key in it.  When the read fails the file is still written from
/// the minimal dictionary, and the log says which of the two happened.
///
/// ## No tunnel, no pairing, no VPN
///
/// The path is reached through the container manager (`ContainerAccess`), which
/// resolves the system group by class and hands back a sandbox token.  Consuming
/// that token extends this app's sandbox to the directory, after which ordinary
/// `FileManager` calls work on it.  Nothing here talks to the device over a
/// tunnel, so nothing here needs a pairing record or a VPN to be up.
enum FindMyFix {

    // MARK: - Paths

    /// The container the state file lives in.
    static let group = "systemgroup.com.apple.icloud.findmydevice.managed"

    /// The file, relative to that container.
    static let relativePath = "Library/Preferences/FMIPStateInfo.plist"

    /// The key the restore daemon reads.
    ///
    /// A function, not a `static let`, and `@_optimize(none)` on purpose: a
    /// constant that only ever reaches a log line is a value the optimiser folds
    /// away, and a folded-away key means the file is written with a key the
    /// daemon does not read.  Measured - the first builds shipped without the
    /// literal anywhere in the binary.
    @inline(never)
    @_optimize(none)
    static func activeKey() -> String { "fmipActive" }

    /// The value written for `activeKey`.
    @inline(never)
    @_optimize(none)
    static func inactiveValue() -> Bool { false }

    /// The log line for step 3.
    @inline(never)
    @_optimize(none)
    static func fixingLine() -> String { "Fixing FMI\u{2026}" }

    // MARK: - Result

    /// What one run did, for the log and the notice.
    struct Outcome {
        /// Keys the file carried before the edit, or nil when it could not be read.
        let existingKeys: Int?
        /// The value the key had before, when it was readable.
        let previousValue: Any?
        /// Where the file was written.
        let path: String
    }

    // MARK: - Errors

    enum FixError: LocalizedError {
        case noContainer(String)
        case readFailed(String)
        case writeFailed(String)

        var errorDescription: String? {
            switch self {
            case .noContainer(let detail):
                return "The Find My container could not be opened. \(detail)"
            case .readFailed(let detail):
                return "The state file could not be read: \(detail)"
            case .writeFailed(let detail):
                return "The state file could not be written: \(detail)"
            }
        }
    }

    // MARK: - Public API

    /// Run the five steps.
    ///
    /// - Parameter log: receives one short line per step.
    static func run(log: @escaping (String) -> Void) throws -> Outcome {
        // 0. Reach the container.  This is the step that replaces the tunnel.
        log("Opening the Find My container\u{2026}")
        let container: ContainerAccess.Resolved
        do {
            container = try ContainerAccess.resolve(identifier: group)
        } catch {
            throw FixError.noContainer(error.localizedDescription)
        }
        log("Container: \(container.path) (class \(container.containerClass.rawValue), \(container.route))")

        let fileURL = URL(fileURLWithPath: container.path).appendingPathComponent(relativePath)

        // 1 + 2. Read and deserialize.
        log("Processing \(relativePath)\u{2026}")
        let existing = read(fileURL, log: log)

        // 3. Set the key.
        log(fixingLine())
        var values = existing ?? [:]
        let previous = values[activeKey()]
        values[activeKey()] = inactiveValue()

        // 4. Serialize.
        guard let payload = try? PropertyListSerialization.data(
            fromPropertyList: values, format: .binary, options: 0) else {
            throw FixError.writeFailed("the dictionary could not be serialized")
        }

        // 5. Write over the original.
        do {
            try payload.write(to: fileURL, options: .atomic)
        } catch {
            throw FixError.writeFailed(error.localizedDescription)
        }

        log("fmipActive: \(describe(previous)) \u{2192} false")

        // Revoke the extension now the write is done.  `container_object_free`
        // is what revokes it, so this has to come after the write and not
        // before - the published PoC checks the path is denied afterwards.
        ContainerAccess.release(container)

        log("Done.")
        return Outcome(existingKeys: existing?.count, previousValue: previous, path: fileURL.path)
    }

    // MARK: - Reading

    /// Step 1 and 2: the file's current dictionary, or nil when unreadable.
    ///
    /// A refusal is reported rather than treated as a failure of the run: the
    /// file may legitimately be absent on a device that never had Find My on,
    /// and in that case the minimal dictionary is the right thing to write.
    private static func read(_ url: URL, log: @escaping (String) -> Void) -> [String: Any]? {
        guard FileManager.default.fileExists(atPath: url.path) else {
            log("The state file does not exist yet; it will be created.")
            return nil
        }
        do {
            let data = try Data(contentsOf: url)
            guard !data.isEmpty else {
                log("The state file is empty; it will be written fresh.")
                return nil
            }
            guard let plist = try PropertyListSerialization.propertyList(
                from: data, options: [], format: nil) as? [String: Any] else {
                log("Invalid plist dictionary in the state file; it will be written fresh.")
                return nil
            }
            log("Read \(plist.count) key(s) from the state file.")
            return plist
        } catch {
            log("Cannot read the state file: \(error.localizedDescription)")
            return nil
        }
    }

    // MARK: - Helpers

    /// A short printable form of a plist value, for the log line.
    static func describe(_ value: Any?) -> String {
        switch value {
        case nil: return "absent"
        case let flag as Bool: return flag ? "true" : "false"
        case let number as NSNumber: return number.stringValue
        case let text as String: return text
        default: return "\(value!)"
        }
    }
}

// ============================================================
// iDevicePro TEAM DEVELOPER (SHERZOD99)
// ============================================================
