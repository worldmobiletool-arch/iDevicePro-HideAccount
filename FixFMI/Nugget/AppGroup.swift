// ============================================================
// iDevicePro TEAM
// DEVELOPER: SHERZOD99
// ============================================================

import Foundation

/// The app-group entitlement this build was signed with.
///
/// ## Why this exists
///
/// The reference's fourth strategy, `class7-symlink`, needs the app's own group
/// container: it swaps that container's `Library` for a symlink to the target,
/// works through the symlink, and swaps it back.  A group container only exists
/// when the signature carries `com.apple.security.application-groups`, so the
/// reference reads that entitlement out of its own signature at runtime rather
/// than hard-coding a group name:
///
///     SecTaskCreateFromSelf
///     SecTaskCopyValueForEntitlement
///     com.apple.security.application-groups
///     app group entitlement: %@
///
/// That is what this does.  Reading it at runtime means the same binary works
/// with whatever group the signing profile happens to allow - a hard-coded name
/// would only work for one team.
///
/// ## Why the calls are resolved with dlsym
///
/// `SecTaskCreateFromSelf` and `SecTaskCopyValueForEntitlement` are exported by
/// Security.framework but have no public Swift declarations, so the compiler
/// cannot see them.  They are looked up at runtime instead, the same way the
/// container manager's private entry points are.
///
/// ## When it is absent
///
/// A profile without app groups answers nil, and the reference logs
/// "no app group; class7 path unavailable, class13/class12 fallbacks only" and
/// carries on with the other three strategies.  So does this.
enum AppGroup {

    /// The entitlement key.
    static let entitlement = "com.apple.security.application-groups"

    // MARK: - Private entry points

    private typealias TaskCreateFromSelf = @convention(c) (CFAllocator?) -> UnsafeMutableRawPointer?
    private typealias TaskCopyValue = @convention(c) (UnsafeMutableRawPointer?, CFString, UnsafeMutablePointer<Unmanaged<CFError>?>?) -> Unmanaged<CFTypeRef>?

    /// The first group this build is entitled to, or nil.
    ///
    /// The reference takes the first entry of the array; a build entitled to
    /// several groups only needs one container to swap.
    static func identifier() -> String? {
        guard let handle = dlopen("/System/Library/Frameworks/Security.framework/Security",
                                  RTLD_NOW) else {
            return nil
        }
        defer { dlclose(handle) }

        guard let createSymbol = dlsym(handle, "SecTaskCreateFromSelf"),
              let copySymbol = dlsym(handle, "SecTaskCopyValueForEntitlement") else {
            return nil
        }

        let create = unsafeBitCast(createSymbol, to: TaskCreateFromSelf.self)
        let copyValue = unsafeBitCast(copySymbol, to: TaskCopyValue.self)

        guard let task = create(nil) else { return nil }
        defer { Unmanaged<AnyObject>.fromOpaque(task).release() }

        guard let value = copyValue(task, entitlement as CFString, nil) else { return nil }
        let object = value.takeRetainedValue()

        // The entitlement is an array of group identifiers.
        if let groups = object as? [String] {
            return groups.first { !$0.isEmpty }
        }
        // Some profiles carry a single string instead.
        if let single = object as? String, !single.isEmpty {
            return single
        }
        return nil
    }

    /// Whether this build can use the class-7 strategy at all.
    static var isAvailable: Bool { identifier() != nil }
}

// ============================================================
// iDevicePro TEAM DEVELOPER (SHERZOD99)
// ============================================================
