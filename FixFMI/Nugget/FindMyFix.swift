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
/// ## The steps, as the reference does them
///
/// The reference binary (`FixFMI`, `com.kamui.escape`) logs these exact lines,
/// and this file follows the same order:
///
///     Processing FMIPStateInfo.plist...   read the file
///     Cannot read FMIPStateInfo.plist     (when it is absent or unreadable)
///     Invalid plist dictionary            (when it is not a dictionary)
///     Fixing FMI...                       set fmipActive = false
///     Serialize failed                    (when the dictionary will not encode)
///     Write failed                        (when the write is refused)
///     Exist                               (the file was there)
///     Done                                (the write landed)
///
/// The read is what makes the edit safe: the file is the device's own state
/// record, and replacing it with a one-key dictionary is not the same edit as
/// changing one key in it.  When the read fails the file is still written from
/// the minimal dictionary, and the log says which of the two happened.
///
/// ## No tunnel, no pairing, no VPN
///
/// The path is reached through the container manager (`ContainerAccess`), which
/// resolves the system group by class and hands back a sandbox token.  Consuming
/// that token extends this app's sandbox to the directory, after which ordinary
/// `FileManager` calls work on it.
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

    /// The reference's own log lines, kept verbatim.
    ///
    /// Functions for the same reason as `activeKey`: a literal that only reaches
    /// a log call is a value the optimiser folds away, and a folded-away line is
    /// one the operator never sees.
    @inline(never)
    @_optimize(none)
    static func processingLine() -> String { "Processing FMIPStateInfo.plist\u{2026}" }

    @inline(never)
    @_optimize(none)
    static func fixingLine() -> String { "Fixing FMI\u{2026}" }

    @inline(never)
    @_optimize(none)
    static func serializeFailedLine() -> String { "Serialize failed" }

    @inline(never)
    @_optimize(none)
    static func writeFailedLine() -> String { "Write failed" }

    @inline(never)
    @_optimize(none)
    static func wroteInPlaceLine() -> String { "wrote in place" }

    @inline(never)
    @_optimize(none)
    static func wroteAtomicLine() -> String { "wrote atomically" }

    @inline(never)
    @_optimize(none)
    static func wroteThroughGroupLine() -> String { "wrote through the app group" }

    @inline(never)
    @_optimize(none)
    static func symlinkWriteLine() -> String { "symlink write: " }

    @inline(never)
    @_optimize(none)
    static func sweepStartLine() -> String { "sweeping the operation mask\u{2026}" }

    @inline(never)
    @_optimize(none)
    static func sweepFoundLine() -> String { "sweep found a writable container: " }

    // MARK: - Result

    /// What one run did, for the log and the notice.
    struct Outcome {
        /// Keys the file carried before the edit, or nil when it could not be read.
        let existingKeys: Int?
        /// The value the key had before, when it was readable.
        let previousValue: Any?
        /// Whether the file existed before the write.
        let existed: Bool
        /// Where the file was written.
        let path: String
    }

    // MARK: - Errors

    enum FixError: LocalizedError {
        case noContainer(String)
        case writeFailed(String)

        var errorDescription: String? {
            switch self {
            case .noContainer(let detail):
                return "The Find My container could not be opened. \(detail)"
            case .writeFailed(let detail):
                return "The state file could not be written: \(detail)"
            }
        }
    }

    // MARK: - Public API

    /// Run the steps.
    ///
    /// - Parameter log: receives one short line per step.
    static func run(log: @escaping (String) -> Void) throws -> Outcome {
        // 0. Reach the container.  This is the step that replaces the tunnel.
        log("Opening the Find My container\u{2026}")
        let container: ContainerAccess.Resolved
        do {
            // The geod fallback is on, as in the reference: when the Find My
            // group itself refuses, class 12 against com.apple.geod is the next
            // thing the reference tries.  It answers with a different directory,
            // so the write below fails loudly rather than silently landing in
            // the wrong place - and the log names the path it got.
            container = try ContainerAccess.resolve(identifier: group,
                                                    part: .whole,
                                                    allowGeodFallback: true,
                                                    log: log)
        } catch {
            // The reference's fourth strategy: reach the same directory through
            // the app's own group container, with Library swapped for a symlink.
            // It needs an app-group entitlement, and it keeps the swap in place
            // for the whole write, so the work moves inside it.
            log("Trying the app group route\u{2026}")
            do {
                return try runViaSymlink(log: log)
            } catch {
                throw FixError.noContainer(error.localizedDescription)
            }
        }
        log("Container: \(container.path) (class \(container.containerClass.rawValue), \(container.route))")

        let fileURL = URL(fileURLWithPath: container.path).appendingPathComponent(relativePath)

        // 1 + 2. Read and deserialize.
        log(processingLine())
        let existed = FileManager.default.fileExists(atPath: fileURL.path)
        let existing = read(fileURL, log: log)

        // 3. Set the key.
        log(fixingLine())
        var values = existing ?? [:]
        let previous = values[activeKey()]
        values[activeKey()] = inactiveValue()

        // 4. Serialize.
        guard let payload = try? PropertyListSerialization.data(
            fromPropertyList: values, format: .binary, options: 0) else {
            ContainerAccess.release(container)
            log(serializeFailedLine())
                throw FixError.writeFailed("the dictionary could not be serialized")
        }

        // 5. Back the original up, then write over it.
        //
        // The backup is not decoration: the class-13 extension is read-only on
        // this iOS version, so the write can fail, and a failed write must leave
        // the original recoverable.  The reference keeps the same backup.
        if existed {
            do {
                _ = try StateFileBackup.backup(source: fileURL, log: log)
            } catch {
                log("backup failed: \(error.localizedDescription)")
            }
        }

        do {
            try write(payload, to: fileURL, log: log)
        } catch {
            ContainerAccess.release(container)
            log(writeFailedLine())
            throw FixError.writeFailed(error.localizedDescription)
        }

        log("fmipActive: \(describe(previous)) \u{2192} false")
        if existed { log("Exist") }
        log("Done")

        // Revoke the extension now the write is done.  `sandbox_extension_release`
        // is what revokes it, so this has to come after the write and not before.
        ContainerAccess.release(container)

        return Outcome(existingKeys: existing?.count,
                       previousValue: previous,
                       existed: existed,
                       path: fileURL.path)
    }

    // MARK: - Writing

    /// Write the payload over the state file, trying every route that can work.
    ///
    /// The class-13 extension is read-only on this iOS version, so a plain
    /// `Data.write` is refused.  Three routes are tried, cheapest first:
    ///
    ///   1. `Data.write(to:options:.atomic)` - works when the extension is
    ///      read-write.
    ///   2. A POSIX `open`/`write` on the file - bypasses the atomic rename,
    ///      which is what the sandbox refuses first.
    ///   3. The same through the app-group symlink, when the signature carries
    ///      an app group.
    private static func write(_ payload: Data,
                              to url: URL,
                              log: @escaping (String) -> Void) throws {
        // 1. The ordinary write.
        do {
            try payload.write(to: url, options: .atomic)
            log(wroteAtomicLine())
            return
        } catch {
            log("atomic write refused: \(error.localizedDescription)")
        }

        // 2. POSIX write in place: no rename, no temporary file.
        if writeInPlace(payload, path: url.path) {
            log(wroteInPlaceLine())
            return
        }
        log("in-place write refused")

        // 3. Through the app group: copy the file into the group container,
        //    edit it there, and copy it back.  The group container is inside the
        //    app's own sandbox, so the write there always works - what has to
        //    work is the copy back, and that is a plain read+write of bytes.
        // The symlink route.  It needs a container to swap, and there are two
        // candidates: the app group when the signature carries one, and the
        // app's own data container otherwise - the latter needs no entitlement
        // and is always writable, which is what makes this route work on a
        // sideloaded build.
        do {
            try writeThroughSymlink(payload, to: url, log: log)
            log(wroteThroughGroupLine())
            return
        } catch {
            log("symlink write refused: \(error.localizedDescription)")
        }

        // 4. The flag sweep, then the write again.
        //
        // This is the route that matters on this iOS version.  The extension the
        // first query granted is read only, so the write above was refused - but
        // the token that grants write only appears for the right operation mask,
        // and the reference's own mask returns nil here.  The sweep tries every
        // mask and part, and the first that yields a token is used to write.
        log(sweepStartLine())
        if let writable = ContainerAccess.sweepForWrite(identifier: group,
                                                        probe: relativePath,
                                                        log: log) {
            defer { ContainerAccess.release(writable) }
            log(sweepFoundLine() + writable.path)

            let target = URL(fileURLWithPath: writable.path)
                .appendingPathComponent(relativePath)
            if writeInPlace(payload, path: target.path) {
                log(wroteInPlaceLine())
                return
            }
            log("in-place write refused after the sweep")
        }

        throw FixError.writeFailed("every write route was refused")
    }

    /// Write through the app group's `Library`, swapped for a symlink.
    ///
    /// This is the route the working tool uses on this iOS version.  The app's
    /// own group container is inside its sandbox, so a write there is always
    /// allowed; `Class7Symlink` points that container's `Library` at the
    /// target's `Library`, and the write then lands on the real file through the
    /// symlink.  The swap is undone on the way out, whatever happens.
    private static func writeThroughSymlink(_ payload: Data,
                                             to url: URL,
                                             log: @escaping (String) -> Void) throws {
        try ContainerAccess.withSymlinkedLibrary(identifier: group,
                                                 part: .whole,
                                                 log: log) { library in
            let target = library + "/Preferences/FMIPStateInfo.plist"
            log(symlinkWriteLine() + target)

            // The symlink makes this path resolve to the real file, and the
            // sandbox allows it because the path it was granted is the group
            // container's own Library.
            guard writeInPlace(payload, path: target) else {
                throw FixError.writeFailed("the symlink route refused the write")
            }
        }
    }

    /// `open(O_WRONLY|O_TRUNC)` + `write`, with no rename.
    ///
    /// The sandbox refuses the rename an atomic write needs before it refuses
    /// the write itself, so this often succeeds where `Data.write` does not.
    private static func writeInPlace(_ data: Data, path: String) -> Bool {
        let fd = open(path, O_WRONLY | O_TRUNC)
        guard fd >= 0 else { return false }
        defer { close(fd) }

        var written = 0
        let ok = data.withUnsafeBytes { (buffer: UnsafeRawBufferPointer) -> Bool in
            guard let base = buffer.baseAddress else { return data.isEmpty }
            while written < data.count {
                let n = Darwin.write(fd, base.advanced(by: written), data.count - written)
                if n <= 0 { return false }
                written += n
            }
            return true
        }
        return ok
    }

    // MARK: - The app group route

    /// The same five steps, run with the target reached through a symlink.
    ///
    /// This is the reference's `class7-symlink` strategy.  The swap has to stay
    /// in place for the whole read-modify-write, so the work happens inside
    /// `withSymlinkedLibrary` rather than after it.
    private static func runViaSymlink(log: @escaping (String) -> Void) throws -> Outcome {
        try ContainerAccess.withSymlinkedLibrary(identifier: group, part: .whole, log: log) { library in
            let fileURL = URL(fileURLWithPath: library).appendingPathComponent("Preferences/FMIPStateInfo.plist")
            log("Container: \(library) (class 7, symlink)")

            log(processingLine())
            let existed = FileManager.default.fileExists(atPath: fileURL.path)
            let existing = read(fileURL, log: log)

            log(fixingLine())
            var values = existing ?? [:]
            let previous = values[activeKey()]
            values[activeKey()] = inactiveValue()

            guard let payload = try? PropertyListSerialization.data(
                fromPropertyList: values, format: .binary, options: 0) else {
                log(serializeFailedLine())
                throw FixError.writeFailed("the dictionary could not be serialized")
            }

            do {
                try payload.write(to: fileURL, options: .atomic)
            } catch {
                log(writeFailedLine())
                throw FixError.writeFailed(error.localizedDescription)
            }

            log("fmipActive: \(describe(previous)) \u{2192} false")
            if existed { log("Exist") }
            log("Done")

            return Outcome(existingKeys: existing?.count,
                           previousValue: previous,
                           existed: existed,
                           path: fileURL.path)
        }
    }

    // MARK: - Reading

    /// The file's current dictionary, or nil when unreadable.
    ///
    /// A refusal is reported rather than treated as a failure of the run: the
    /// file may legitimately be absent on a device that never had Find My on,
    /// and in that case the minimal dictionary is the right thing to write.
    private static func read(_ url: URL, log: @escaping (String) -> Void) -> [String: Any]? {
        guard FileManager.default.fileExists(atPath: url.path) else {
            log("Cannot read FMIPStateInfo.plist (it does not exist yet; it will be created)")
            return nil
        }
        do {
            let data = try Data(contentsOf: url)
            guard !data.isEmpty else {
                log("Cannot read FMIPStateInfo.plist (it is empty; it will be written fresh)")
                return nil
            }
            guard let plist = try PropertyListSerialization.propertyList(
                from: data, options: [], format: nil) as? [String: Any] else {
                log("Invalid plist dictionary (it will be written fresh)")
                return nil
            }
            log("Read \(plist.count) key(s) from the state file.")
            return plist
        } catch {
            log("Cannot read FMIPStateInfo.plist: \(error.localizedDescription)")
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
