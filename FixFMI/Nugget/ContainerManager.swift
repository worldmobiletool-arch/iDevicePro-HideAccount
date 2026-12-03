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
/// ## Two different setters, and using the wrong one matches nothing
///
/// The query has two ways to name what it is looking for, and they are not
/// interchangeable:
///
///   * `container_query_set_identifiers` takes a **single xpc string** - the
///     bundle identifier - and is what an app container (class 7) is found by.
///   * `container_query_set_group_identifiers` takes an **xpc array of
///     strings** - the group identifiers - and is what a group container
///     (class 13 / 12) is found by.
///
/// The first version of this file passed a bare string to the group setter,
/// which is not an array, so the query matched nothing and every class answered
/// "no container was found".  Both setters are implemented here and the caller
/// picks by class.
struct ContainerManager {

    // MARK: - Types

    private typealias QueryCreate = @convention(c) () -> UnsafeMutableRawPointer?
    private typealias QuerySetClass = @convention(c) (UnsafeMutableRawPointer?, UInt64) -> Void
    private typealias QuerySetIdentifiers = @convention(c) (UnsafeMutableRawPointer?, UnsafeMutableRawPointer?) -> Void
    private typealias QuerySetGroupIdentifiers = @convention(c) (UnsafeMutableRawPointer?, UnsafeMutableRawPointer?) -> Void
    private typealias QueryGetSingleResult = @convention(c) (UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer?
    private typealias QueryFree = @convention(c) (UnsafeMutableRawPointer?) -> Void
    private typealias ObjectGetPath = @convention(c) (UnsafeMutableRawPointer?) -> UnsafePointer<CChar>?
    private typealias CopySandboxToken = @convention(c) (UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer?
    private typealias XPCStringCreate = @convention(c) (UnsafePointer<CChar>) -> UnsafeMutableRawPointer?
    private typealias XPCArrayCreate = @convention(c) (UnsafePointer<UnsafeMutableRawPointer?>?, Int) -> UnsafeMutableRawPointer?
    private typealias XPCRelease = @convention(c) (UnsafeMutableRawPointer?) -> Void
    private typealias SandboxConsume = @convention(c) (UnsafePointer<CChar>) -> Int64

    // MARK: - Symbols

    private let queryCreate: QueryCreate
    private let querySetClass: QuerySetClass
    private let querySetIdentifiers: QuerySetIdentifiers
    private let querySetGroupIdentifiers: QuerySetGroupIdentifiers
    private let queryGetSingleResult: QueryGetSingleResult
    private let queryFree: QueryFree
    private let objectGetPath: ObjectGetPath
    private let copySandboxToken: CopySandboxToken
    private let xpcStringCreate: XPCStringCreate
    private let xpcArrayCreate: XPCArrayCreate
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
        queryGetSingleResult = try symbol("container_query_get_single_result", as: QueryGetSingleResult.self)
        queryFree = try symbol("container_query_free", as: QueryFree.self)
        objectGetPath = try symbol("container_object_get_path", as: ObjectGetPath.self)
        copySandboxToken = try symbol("container_copy_sandbox_token", as: CopySandboxToken.self)
        xpcStringCreate = try symbol("xpc_string_create", as: XPCStringCreate.self)
        xpcArrayCreate = try symbol("xpc_array_create", as: XPCArrayCreate.self)
        xpcRelease = try symbol("xpc_release", as: XPCRelease.self)
        sandboxConsume = try symbol("sandbox_extension_consume", as: SandboxConsume.self)
    }

    // MARK: - Resolve

    /// One container, by class and identifier.
    ///
    /// The setter is chosen by class: a group container is named by an array of
    /// group identifiers, an app container by its bundle identifier.  Passing
    /// the wrong shape is silent - the query simply matches nothing.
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
            // An array of one.  `xpc_array_create` takes a C array of objects
            // and a count; the array retains its element, so the string is
            // released by the defer above and the array by the one below.
            var element: UnsafeMutableRawPointer? = string
            let array = withUnsafePointer(to: &element) { pointer in
                xpcArrayCreate(pointer, 1)
            }
            guard let array else {
                throw ContainerAccess.AccessError.queryFailed("xpc_array_create returned nil")
            }
            defer { xpcRelease(array) }
            querySetGroupIdentifiers(query, array)
        } else {
            querySetIdentifiers(query, string)
        }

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
