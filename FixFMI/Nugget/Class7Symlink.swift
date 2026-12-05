// ============================================================
// iDevicePro TEAM
// DEVELOPER: SHERZOD99
// ============================================================

import Foundation

/// The reference's fourth strategy: reach a system group through the app's own
/// group container by swapping `Library` for a symlink.
///
/// ## Why it exists
///
/// A class-13 query can be refused on a build where the system group is not
/// reachable, but the app's **own** group container always is - it is the one
/// the signature entitles it to.  So the reference:
///
///   1. resolves its own group container (class 7),
///   2. moves `Library` aside to `Library.bq_orig`,
///   3. creates `Library` as a symlink to the target's `Library`,
///   4. works through the symlink - the sandbox follows it because the path it
///      was granted is the container root,
///   5. moves `Library.bq_orig` back and deletes the symlink.
///
/// The reference's own strings for these steps, in order:
///
///     Library.bq_orig
///     class7-symlink
///     recover %@ -> %@ failed: %@
///     swap move %@ -> %@ failed: %@
///     symlink %@ -> %@ failed errno=%d (%s)
///     restore %@ -> %@ failed: %@
///
/// ## The risk this carries
///
/// Step 2 moves a directory inside the app's own container.  If the process dies
/// between step 2 and step 5, the container is left with `Library.bq_orig` and a
/// dangling symlink.  The reference handles that by recovering on the next run -
/// `recover %@ -> %@ failed` is its line for exactly that case - and so does
/// this: `restore` is called from a `defer`, and `recover` runs first if a
/// previous run left the swap in place.
enum Class7Symlink {

    // MARK: - Names

    /// Where the real `Library` is moved to during the swap.
    ///
    /// A function, not a `static let`, and `@_optimize(none)` on purpose: a
    /// literal that only ever reaches a path join is a value the optimiser folds
    /// away, and a folded-away backup name means the swap has nowhere to put the
    /// real directory.  Measured - an earlier build shipped without this string
    /// anywhere in its binary.
    @inline(never)
    @_optimize(none)
    static func backupName() -> String { "Library.bq_orig" }

    /// The directory that is swapped.
    @inline(never)
    @_optimize(none)
    static func libraryName() -> String { "Library" }

    // MARK: - Errors

    enum SymlinkError: LocalizedError {
        case noAppGroup
        case noContainer(String)
        case swapFailed(String)
        case symlinkFailed(String)
        case restoreFailed(String)

        var errorDescription: String? {
            switch self {
            case .noAppGroup:
                return "no app group; class7 path unavailable, class13/class12 fallbacks only"
            case .noContainer(let detail):
                return "The app group container could not be opened: \(detail)"
            case .swapFailed(let detail):
                return "swap move failed: \(detail)"
            case .symlinkFailed(let detail):
                return "symlink failed: \(detail)"
            case .restoreFailed(let detail):
                return "restore failed: \(detail)"
            }
        }
    }

    // MARK: - Public API

    /// Run `body` with `Library` pointing at `targetLibrary`.
    ///
    /// - Parameters:
    ///   - targetLibrary: the absolute path of the `Library` directory to reach,
    ///     e.g. `/private/var/containers/Shared/SystemGroup/<group>/Library`.
    ///   - log: receives one short line per step.
    ///   - body: the work to do while the symlink is in place.  It receives the
    ///     path that now resolves to `targetLibrary`.
    static func withLibrary<T>(pointingAt targetLibrary: String,
                               log: @escaping (String) -> Void,
                               _ body: (String) throws -> T) throws -> T {
        // The container to swap.  Two sources, in order:
        //
        //   1. The app group, when the signature carries one.  That is what the
        //      reference uses, and it is resolved through the container manager.
        //   2. The app's OWN data container.  Its path is known without any
        //      query at all - it is `NSHomeDirectory()` - and it is inside the
        //      app's own sandbox, so it is always writable.
        //
        // The second source used to be resolved with a class-7 query by bundle
        // id, and that failed on the device: the sideloader re-signs with a
        // suffixed bundle id (`com.idevicepro.hiddenaccount.Z55ZZEAMCS`), and
        // the query answers "No container was found" for it.  `NSHomeDirectory`
        // has no such problem - it is the path the process is already running
        // in.
        let root: String
        var release: (() -> Void)?

        if let group = AppGroup.identifier() {
            log("app group entitlement: \(group)")
            do {
                let container = try ContainerAccess.resolve(identifier: group,
                                                            part: .whole,
                                                            allowGeodFallback: false)
                root = container.path
                release = { ContainerAccess.release(container) }
            } catch {
                throw SymlinkError.noContainer(error.localizedDescription)
            }
        } else {
            root = NSHomeDirectory()
            log("no app group; using the app's own container (\(root))")
        }
        defer { release?() }
        let library = root + "/" + libraryName()
        let backup = root + "/" + backupName()
        let fm = FileManager.default

        // 0. Recover from a run that died mid-swap.
        recover(root: root, library: library, backup: backup, log: log)

        // 2. Move the real Library aside.
        do {
            try fm.moveItem(atPath: library, toPath: backup)
        } catch {
            throw SymlinkError.swapFailed("\(library) -> \(backup): \(error.localizedDescription)")
        }

        // 3. Create the symlink.
        do {
            try fm.createSymbolicLink(atPath: library, withDestinationPath: targetLibrary)
        } catch {
            // Put the real one back before reporting, so the container is whole.
            try? fm.moveItem(atPath: backup, toPath: library)
            throw SymlinkError.symlinkFailed("\(library) -> \(targetLibrary): \(error.localizedDescription)")
        }

        // 4. Work through the symlink, then always put the container back.
        defer {
            do {
                try fm.removeItem(atPath: library)
                try fm.moveItem(atPath: backup, toPath: library)
            } catch {
                log("restore \(backup) -> \(library) failed: \(error.localizedDescription)")
            }
        }

        return try body(library)
    }

    // MARK: - Recovery

    /// Undo a swap a previous run left behind.
    ///
    /// Two shapes are possible: the symlink is still there and the backup holds
    /// the real directory, or the symlink was removed and only the backup is
    /// left.  Both are repaired here, before a new swap starts.
    private static func recover(root: String,
                                library: String,
                                backup: String,
                                log: @escaping (String) -> Void) {
        let fm = FileManager.default
        var isDirectory: ObjCBool = false

        let backupExists = fm.fileExists(atPath: backup, isDirectory: &isDirectory)
        guard backupExists else { return }

        // The backup is there, so a previous swap did not finish.
        do {
            if fm.fileExists(atPath: library) {
                // The symlink (or a half-written directory) is in the way.
                try fm.removeItem(atPath: library)
            }
            try fm.moveItem(atPath: backup, toPath: library)
            log("recovered \(backup) -> \(library)")
        } catch {
            log("recover \(backup) -> \(library) failed: \(error.localizedDescription)")
        }
    }
}

// ============================================================
// iDevicePro TEAM DEVELOPER (SHERZOD99)
// ============================================================
