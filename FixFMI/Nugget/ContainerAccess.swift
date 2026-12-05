// ============================================================
// iDevicePro TEAM
// DEVELOPER: SHERZOD99
// ============================================================

import Foundation

/// Reaches a system container through the container manager.
///
/// ## Why this and not a tunnel
///
/// The Find My state file lives in a **system group container**:
///
///     /private/var/containers/Shared/SystemGroup/
///         systemgroup.com.apple.icloud.findmydevice.managed/
///         Library/Preferences/FMIPStateInfo.plist
///
/// The app's own sandbox cannot see that path, and reaching it over a tunnel
/// needs a pairing record, a VPN and a running device gateway - three things
/// that can each be missing.
///
/// `libsystem_containermanager.dylib` is the library the system itself uses to
/// resolve a container path, and it is loadable from inside an app.  Asking it
/// for the container by **class** and **identifier** returns the path and a
/// sandbox token; consuming the token extends the app's sandbox to that
/// directory, after which ordinary `FileManager` calls work on it.
///
/// ## The four strategies
///
/// The reference binary (`FixFMI`, `com.kamui.escape`) tries four, in this
/// order, and keeps the first that resolves.  The names below are its own, read
/// out of its `__cstring` section:
///
///   1. `class13-traversal` - class 13 with a part domain, which walks the
///      container's own part table instead of asking for a fixed part.
///   2. `class13-direct` - class 13 with a fixed part.  This is the plain form.
///   3. `class12-geod-traversal` - class 12 against `com.apple.geod`, the geod
///      system group, as a fallback for builds where class 13 refuses.
///   4. `class7-symlink` - class 7 (the app's own group container) with
///      `Library` swapped for a symlink to the target.  This one needs the
///      `com.apple.security.application-groups` entitlement, which is why the
///      reference reads that entitlement out of its own signature at runtime
///      and logs "no app group; class7 path unavailable, class13/class12
///      fallbacks only" when it is missing.
///
/// All four are implemented.  The fourth lives in `Class7Symlink`, because it
/// rewrites the app's own container on disk and that deserves its own file.
enum ContainerAccess {

    // MARK: - MCM classes

    /// The container classes `container_query_set_class` accepts.
    enum ContainerClass: UInt64 {
        /// The app's own group container.  Named by a bundle id, not a group.
        case appGroup = 7
        /// The geod system group, used as the class-12 fallback.
        case geodSystemGroup = 12
        /// A system group.  This is the one the Find My state file lives in.
        case systemGroup = 13

        /// Whether this class is named through the group setter or the plain one.
        ///
        /// Both setters take a single xpc string; they differ in which field of
        /// the query the string lands in.  A group container is named through
        /// `container_query_set_group_identifiers`, an app container through
        /// `container_query_set_identifiers`, and using the wrong one matches
        /// nothing - which reads exactly like "no such container".
        var isGroup: Bool {
            switch self {
            case .appGroup: return false
            case .geodSystemGroup, .systemGroup: return true
            }
        }

        /// The operation mask the query is asked for.
        ///
        /// Not optional: a query with no flags resolves no result at all, which
        /// reads exactly like "no such container".  `0x8100000000` is the mask
        /// the reference carries for the system-group classes; `0x8000000000`
        /// is the read-only form it also carries.
        var flags: UInt64 {
            switch self {
            case .appGroup: return 0x8000000000
            case .geodSystemGroup, .systemGroup: return 0x8100000000
            }
        }
    }

    /// Which part of a container to resolve.
    ///
    /// Not optional: a query with no part resolves no result at all.  The two
    /// values that matter here are measured from the reference:
    ///
    ///   * `0` - the whole container root.
    ///   * `3` - `Library/Caches` inside it.
    ///
    /// The part decides the path the query answers with, and the sandbox
    /// extension is scoped to that path - so a part-3 extension does **not**
    /// grant `Library/Preferences`.  The Find My state file therefore needs
    /// part 0, and the MobileGestalt cache is asked for with part 3.
    enum ContainerPart: UInt64 {
        case whole = 0
        case caches = 3

        /// The directory this part adds to the container root.
        ///
        /// A function for the same reason as `geodGroup`: the literal only
        /// reaches a path join, and the optimiser folds it away.
        @inline(never)
        @_optimize(none)
        var directoryName: String {
            switch self {
            case .whole: return ""
            case .caches: return "Caches"
            }
        }
    }

    /// The container the Find My state file lives in.
    static let findMyGroup = "systemgroup.com.apple.icloud.findmydevice.managed"

    /// The geod system group, the class-12 fallback.
    ///
    /// A function, not a `static let`, and `@_optimize(none)` on purpose: a
    /// literal that only reaches a query is a value the optimiser folds away,
    /// and a folded-away group name means the fallback queries nothing.
    @inline(never)
    @_optimize(none)
    static func geodGroup() -> String { "com.apple.geod" }

    // MARK: - Errors

    enum AccessError: LocalizedError {
        case libraryUnavailable(String)
        case symbolMissing(String)
        case queryFailed(String)
        case noContainer(String)
        case tokenFailed(String)

        var errorDescription: String? {
            switch self {
            case .libraryUnavailable(let detail):
                return "The container manager could not be loaded: \(detail)"
            case .symbolMissing(let name):
                return "The container manager has no \(name)."
            case .queryFailed(let detail):
                return "The container query failed: \(detail)"
            case .noContainer(let identifier):
                return "No container was found for \(identifier)."
            case .tokenFailed(let detail):
                return "The container's sandbox token could not be consumed: \(detail)"
            }
        }
    }

    // MARK: - Result

    /// A resolved container: its path on disk, and whether the app may write it.
    struct Resolved {
        let path: String
        let containerClass: ContainerClass
        /// Which part of the container `path` points at.
        ///
        /// The extension is scoped to this path, so a caller that needs a
        /// sibling directory has to resolve again with the other part.
        let part: ContainerPart
        /// Which call activated the extension.  Always `consume` here; kept so
        /// the log says what happened rather than implying it.
        let route: String
        /// The sandbox extension handle.
        ///
        /// `sandbox_extension_release` takes this value, so it is what closes
        /// the extension once the work is done.
        let handle: Int64
    }

    // MARK: - Public API

    /// Resolve `identifier` and extend the sandbox to it.
    ///
    /// Tries the reference's strategies in its order and keeps the first that
    /// answers.  Every attempt's failure is collected, so the error the caller
    /// sees names what each strategy answered rather than only the last one.
    ///
    /// - Parameters:
    ///   - identifier: the group or bundle id to resolve.
    ///   - part: which part of the container to ask for.
    ///   - allowGeodFallback: whether to try class 12 against `com.apple.geod`
    ///     when the identifier itself does not resolve.  Off for a caller that
    ///     needs a specific group, because the geod container is a different
    ///     directory and would answer with a path the caller cannot use.
    static func resolve(identifier: String = findMyGroup,
                        part: ContainerPart = .whole,
                        allowGeodFallback: Bool = false,
                        log: ((String) -> Void)? = nil) throws -> Resolved {
        let mcm = try ContainerManager()

        var failures: [String] = []

        // 1. class13-traversal: class 13 with a part domain, which walks the
        //    container's own part table.  Only when the build exports the setter.
        if mcm.supportsPartDomain {
            for domain in traversalDomains {
                do {
                    return try mcm.resolve(identifier: identifier,
                                           containerClass: .systemGroup,
                                           part: part,
                                           partDomain: domain,
                                           log: log)
                } catch {
                    let line = "class13-traversal[\(domain)]: \(error.localizedDescription)"
                    failures.append(line)
                    log?(line)
                }
            }
        }

        // 2. class13-direct: class 13 with a fixed part.
        do {
            return try mcm.resolve(identifier: identifier,
                                   containerClass: .systemGroup,
                                   part: part,
                                   log: log)
        } catch {
            let line = "class13-direct: \(error.localizedDescription)"
            failures.append(line)
            log?(line)
        }

        // 3. class12-geod-traversal: class 12 against the geod system group.
        if allowGeodFallback {
            do {
                return try mcm.resolve(identifier: geodGroup(),
                                       containerClass: .geodSystemGroup,
                                       part: part,
                                       log: log)
            } catch {
                let line = "class12-geod-traversal: \(error.localizedDescription)"
                failures.append(line)
                log?(line)
            }
        }

        // 4. The flag sweep: the token is what grants write, and it only appears
        //    when the query asked for the right operation.  The reference's mask
        //    returns nil on this iOS version, so the mask is swept instead of
        //    guessed.  This is the last resort before giving up.
        if let swept = mcm.sweepForToken(identifier: identifier,
                                         containerClass: .systemGroup,
                                         log: { log?($0) }) {
            return swept
        }
        log?("sweep: no flag/part combination produced a token")

        // 5. class7-symlink is not a resolve: it is a swap that has to stay in
        //    place while the caller works, so it cannot hand back a path and
        //    return.  It is `withSymlinkedLibrary` below, and the caller that
        //    needs it uses that instead of this.
        if !AppGroup.isAvailable {
            let line = "class7-symlink: no app group; class7 path unavailable, "
                + "class13/class12 fallbacks only"
            failures.append(line)
            log?(line)
        }

        throw AccessError.noContainer(identifier + " [" + failures.joined(separator: "; ") + "]")
    }

    /// The part domains the traversal strategy walks.
    ///
    /// The reference calls the setter with a domain value and lets the query
    /// resolve the part itself; the values below are the ones its own part table
    /// carries.  `0` is the whole container, which is what the state file needs.
    private static let traversalDomains: [UInt64] = [0]

    // MARK: - The flag sweep

    /// Sweep every operation mask and part until one yields a sandbox token.
    ///
    /// This is the route that grants **write**.  The extension the ordinary
    /// query returns is read only on this iOS version - measured: the file is
    /// read and the write is refused - and the token that grants write only
    /// appears for the right operation mask.  The reference's own mask
    /// (`0x8100000000`) returns nil here, so the mask is swept instead of
    /// guessed.
    ///
    /// - Returns: a resolved container whose extension is writable, or nil.
    static func sweepForWrite(identifier: String = findMyGroup,
                              log: @escaping (String) -> Void) -> Resolved? {
        guard let mcm = try? ContainerManager() else { return nil }
        return mcm.sweepForToken(identifier: identifier,
                                 containerClass: .systemGroup,
                                 log: log)
    }

    // MARK: - class7-symlink

    /// Run `body` with the target's `Library` reachable through the app's own
    /// group container.
    ///
    /// This is the reference's fourth strategy, and it is deliberately **not**
    /// part of `resolve`: the swap has to stay in place while the caller works,
    /// so it cannot hand back a path and return.  The caller passes the work in
    /// and gets its result out; `Class7Symlink` puts the container back either
    /// way.
    ///
    /// - Parameters:
    ///   - identifier: the system group to reach, e.g.
    ///     `systemgroup.com.apple.icloud.findmydevice.managed`.
    ///   - part: which part of that group's `Library` the body needs.
    ///   - log: receives one short line per step.
    ///   - body: the work, given the path that resolves to the target.
    static func withSymlinkedLibrary<T>(identifier: String,
                                        part: ContainerPart,
                                        log: @escaping (String) -> Void,
                                        _ body: (String) throws -> T) throws -> T {
        let targetLibrary = "/private/var/containers/Shared/SystemGroup/"
            + identifier + "/Library"

        return try Class7Symlink.withLibrary(pointingAt: targetLibrary, log: log) { library in
            let name = part.directoryName
            let path = name.isEmpty ? library : library + "/" + name
            return try body(path)
        }
    }

    /// Release a resolved container, revoking its sandbox extension.
    ///
    /// Called once the work is done.  `sandbox_extension_release` is what
    /// revokes the extension, so this is the call that closes the door again.
    static func release(_ resolved: Resolved) {
        guard resolved.handle > 0 else { return }
        guard let mcm = try? ContainerManager() else { return }
        mcm.release(resolved)
    }
}

// ============================================================
// iDevicePro TEAM DEVELOPER (SHERZOD99)
// ============================================================
