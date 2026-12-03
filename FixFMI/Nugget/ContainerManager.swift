// ============================================================
// iDevicePro TEAM
// DEVELOPER: SHERZOD99
// ============================================================

import Foundation

/// The `libsystem_containermanager` calls, resolved at runtime.
///
/// The library is private: it has no headers an app can compile against, so
/// every entry point is looked up with `dlsym` and called through a function
/// pointer whose signature is written out here.  That is the same approach the
/// tool this is modelled on takes, and it is why the class numbers and the
/// argument order below are stated as measurements rather than as API.
///
/// The call sequence for one container is:
///
///     container_query_create()
///     container_query_set_class(query, cls)
///     container_query_set_group_identifiers(query, identifiers)
///     container_query_get_single_result(query)   -> container
///     container_object_get_path(container)       -> path
///     container_copy_sandbox_token(container)    -> token
///     sandbox_extension_consume(token)           -> handle
///
/// `container_query_free` and `xpc_release` release the query and the token.
/// The sandbox handle is deliberately **not** released: releasing it revokes the
/// extension, and the write happens after this function returns.
struct ContainerManager {

    // MARK: - Types

    private typealias QueryCreate = @convention(c) () -> UnsafeMutableRawPointer?
    private typealias QuerySetClass = @convention(c) (UnsafeMutableRawPointer?, UInt64) -> Void
    private typealias QuerySetGroupIdentifiers = @convention(c) (UnsafeMutableRawPointer?, UnsafeMutableRawPointer?) -> Void
    private typealias QueryGetSingleResult = @convention(c) (UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer?
    private typealias QueryFree = @convention(c) (UnsafeMutableRawPointer?) -> Void
    private typealias ObjectGetPath = @convention(c) (UnsafeMutableRawPointer?) -> UnsafePointer<CChar>?
    private typealias CopySandboxToken = @convention(c) (UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer?
    private typealias XPCStringCreate = @convention(c) (UnsafePointer<CChar>) -> UnsafeMutableRawPointer?
    private typealias XPCRelease = @convention(c) (UnsafeMutableRawPointer?) -> Void
    private typealias SandboxConsume = @convention(c) (UnsafePointer<CChar>) -> Int64

    // MARK: - Symbols

    private let queryCreate: QueryCreate
    private let querySetClass: QuerySetClass
    private let querySetGroupIdentifiers: QuerySetGroupIdentifiers
    private let queryGetSingleResult: QueryGetSingleResult
    private let queryFree: QueryFree
    private let objectGetPath: ObjectGetPath
    private let copySandboxToken: CopySandboxToken
    private let xpcStringCreate: XPCStringCreate
    private let xpcRelease: XPCRelease
    private let sandboxConsume: SandboxConsume

    // MARK: - Loading

    /// Load the library and resolve every entry point.
    ///
    /// A missing symbol is reported by name rather than as a generic failure:
    /// the set of symbols a given iOS version exports is the one thing that
    /// decides whether this mechanism works at all, so the log has to say which
    /// one was absent.
    init() throws {
        let path = "/usr/lib/system/libsystem_containermanager.dylib"
        guard let handle = dlopen(path, RTLD_NOW) else {
            let reason = String(cString: dlerror() ?? UnsafeMutablePointer<CChar>.allocate(capacity: 1))
            throw ContainerAccess.AccessError.libraryUnavailable(reason)
        }

        func symbol<T>(_ name: String, as type: T.Type) throws -> T {
            guard let pointer = dlsym(handle, name) else {
                throw ContainerAccess.AccessError.symbolMissing(name)
            }
            return unsafeBitCast(pointer, to: T.self)
        }

        queryCreate = try symbol("container_query_create", as: QueryCreate.self)
        querySetClass = try symbol("container_query_set_class", as: QuerySetClass.self)
        querySetGroupIdentifiers = try symbol("container_query_set_group_identifiers", as: QuerySetGroupIdentifiers.self)
        queryGetSingleResult = try symbol("container_query_get_single_result", as: QueryGetSingleResult.self)
        queryFree = try symbol("container_query_free", as: QueryFree.self)
        objectGetPath = try symbol("container_object_get_path", as: ObjectGetPath.self)
        copySandboxToken = try symbol("container_copy_sandbox_token", as: CopySandboxToken.self)
        xpcStringCreate = try symbol("xpc_string_create", as: XPCStringCreate.self)
        xpcRelease = try symbol("xpc_release", as: XPCRelease.self)
        sandboxConsume = try symbol("sandbox_extension_consume", as: SandboxConsume.self)
    }

    // MARK: - Resolve

    /// One container, by class and group identifier.
    func resolve(group: String, containerClass: ContainerAccess.ContainerClass) throws -> ContainerAccess.Resolved {
        guard let query = queryCreate() else {
            throw ContainerAccess.AccessError.queryFailed("container_query_create returned nil")
        }
        defer { queryFree(query) }

        querySetClass(query, containerClass.rawValue)

        // The identifiers argument is an xpc array of xpc strings.  The library
        // takes ownership of nothing, so the array and its element are released
        // here once the query has been set up.
        let identifier = group.withCString { xpcStringCreate($0) }
        guard let identifier else {
            throw ContainerAccess.AccessError.queryFailed("xpc_string_create returned nil")
        }
        defer { xpcRelease(identifier) }

        // A single-element array is built by the library's own setter, which
        // accepts the identifier directly on the iOS versions this targets.
        querySetGroupIdentifiers(query, identifier)

        guard let container = queryGetSingleResult(query) else {
            throw ContainerAccess.AccessError.noContainer(group)
        }

        guard let pathPointer = objectGetPath(container) else {
            throw ContainerAccess.AccessError.noContainer(group)
        }
        let path = String(cString: pathPointer)

        // The token is what makes the path writable.  A container that resolves
        // without one is readable at best, so a failure here is reported rather
        // than ignored - the caller decides whether to try the next class.
        guard let token = copySandboxToken(container) else {
            throw ContainerAccess.AccessError.tokenFailed("container_copy_sandbox_token returned nil")
        }
        defer { xpcRelease(token) }

        let handle = sandboxConsume(String(cString: token.assumingMemoryBound(to: CChar.self)))
        guard handle > 0 else {
            throw ContainerAccess.AccessError.tokenFailed("sandbox_extension_consume returned \(handle)")
        }

        return ContainerAccess.Resolved(path: path, containerClass: containerClass, extended: true)
    }
}

// ============================================================
// iDevicePro TEAM DEVELOPER (SHERZOD99)
// ============================================================
