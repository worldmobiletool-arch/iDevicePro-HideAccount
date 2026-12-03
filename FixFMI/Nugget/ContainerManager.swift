// ============================================================
// iDevicePro TEAM
// DEVELOPER: SHERZOD99
// ============================================================

import Foundation

/// The `libsystem_containermanager` calls, resolved at runtime.
///
/// The library is private: it has no headers an app can compile against, so
/// every entry point is looked up with `dlsym` and called through a function
/// pointer whose signature is written out here.
///
/// ## The call sequence, and why each argument is what it is
///
///     container_query_create()
///     container_query_set_class(query, 13)
///     container_query_set_group_identifiers(query, xpc_string)   // a STRING
///     container_query_operation_set_flags(query, 0x900000000)
///     container_query_operation_set_part(query, 0)
///     container_query_get_single_result(query)                   -> container
///     container_object_get_path(container)                       -> path
///     container_copy_sandbox_token(container)                    -> token
///     sandbox_extension_consume(token)                           -> handle
///
/// Three details are load-bearing, and the first version of this file got all
/// three wrong:
///
///   * `container_query_set_group_identifiers` takes a **single xpc string**,
///     not an array.  The name says "identifiers" plural but the argument is one
///     object; passing an array makes the query match nothing.  This is the
///     documented shape of the class-13 request in the public PoCs.
///   * The **flags** are not optional.  `0x900000000` is the read/write
///     operation mask the class-13 request uses; without it the query resolves
///     no result at all.
///   * The **part** is not optional either.  `0` is the whole container; `3` is
///     the Caches part, which is what the MobileGestalt PoC asks for.  A query
///     with no part set answers nothing.
struct ContainerManager {

    // MARK: - Types

    private typealias QueryCreate = @convention(c) () -> UnsafeMutableRawPointer?
    private typealias QuerySetClass = @convention(c) (UnsafeMutableRawPointer?, UInt64) -> Void
    private typealias QuerySetIdentifiers = @convention(c) (UnsafeMutableRawPointer?, UnsafeMutableRawPointer?) -> Void
    private typealias QuerySetGroupIdentifiers = @convention(c) (UnsafeMutableRawPointer?, UnsafeMutableRawPointer?) -> Void
    private typealias QuerySetFlags = @convention(c) (UnsafeMutableRawPointer?, UInt64) -> Void
    private typealias QuerySetPart = @convention(c) (UnsafeMutableRawPointer?, UInt64) -> Void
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
    private let querySetIdentifiers: QuerySetIdentifiers
    private let querySetGroupIdentifiers: QuerySetGroupIdentifiers
    private let querySetFlags: QuerySetFlags
    private let querySetPart: QuerySetPart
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
            let reason = dlerror().map { String(cString: $0) } ?? "dlopen returned nil"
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
        querySetIdentifiers = try symbol("container_query_set_identifiers", as: QuerySetIdentifiers.self)
        querySetGroupIdentifiers = try symbol("container_query_set_group_identifiers", as: QuerySetGroupIdentifiers.self)
        querySetFlags = try symbol("container_query_operation_set_flags", as: QuerySetFlags.self)
        querySetPart = try symbol("container_query_operation_set_part", as: QuerySetPart.self)
        queryGetSingleResult = try symbol("container_query_get_single_result", as: QueryGetSingleResult.self)
        queryFree = try symbol("container_query_free", as: QueryFree.self)
        objectGetPath = try symbol("container_object_get_path", as: ObjectGetPath.self)
        copySandboxToken = try symbol("container_copy_sandbox_token", as: CopySandboxToken.self)
        xpcStringCreate = try symbol("xpc_string_create", as: XPCStringCreate.self)
        xpcRelease = try symbol("xpc_release", as: XPCRelease.self)
        sandboxConsume = try symbol("sandbox_extension_consume", as: SandboxConsume.self)
    }

    // MARK: - Resolve

    /// One container, by class and identifier.
    ///
    /// The setter is chosen by class: a group container is named through the
    /// group setter, an app container through the plain one.  Both take a single
    /// xpc string.
    func resolve(identifier: String, containerClass: ContainerAccess.ContainerClass) throws -> ContainerAccess.Resolved {
        guard let query = queryCreate() else {
            throw ContainerAccess.AccessError.queryFailed("container_query_create returned nil")
        }
        defer { queryFree(query) }

        // Class first: the identifier is resolved against the class the query
        // was given, so setting it afterwards matches nothing.
        querySetClass(query, containerClass.rawValue)

        let string = identifier.withCString { xpcStringCreate($0) }
        guard let string else {
            throw ContainerAccess.AccessError.queryFailed("xpc_string_create returned nil")
        }
        defer { xpcRelease(string) }

        if containerClass.isGroup {
            querySetGroupIdentifiers(query, string)
        } else {
            querySetIdentifiers(query, string)
        }

        // Flags and part are not optional: a query without them resolves no
        // result at all, which reads exactly like "no such container".
        querySetFlags(query, containerClass.flags)
        querySetPart(query, containerClass.part)

        guard let container = queryGetSingleResult(query) else {
            throw ContainerAccess.AccessError.noContainer(identifier)
        }

        guard let pathPointer = objectGetPath(container) else {
            throw ContainerAccess.AccessError.noContainer(identifier)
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
