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
        // The public route first: `containerURLForSecurityApplicationGroupIdentifier:`
        // is Foundation's own API for this, and it is what the other tool on this
        // device uses.  It answers only when the signature carries the
        // entitlement, which is exactly the condition this needs.
        if let group = publicGroup() {
            return group
        }

        // The entitlement itself, read out of the signature.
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

    /// The group Foundation itself reports, when the signature carries one.
    ///
    /// `FileManager.containerURL(forSecurityApplicationGroupIdentifier:)` is the
    /// public API for this.  It needs a group name to ask about, so the
    /// entitlement is read first and the name is confirmed through Foundation -
    /// a name the signature does not carry answers nil.
    private static func publicGroup() -> String? {
        guard let name = entitlementGroup() else { return nil }
        let url = FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: name)
        return url == nil ? nil : name
    }

    /// The group name out of the signature, without the Foundation check.
    private static func entitlementGroup() -> String? {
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

        if let groups = object as? [String] {
            return groups.first { !$0.isEmpty }
        }
        if let single = object as? String, !single.isEmpty {
            return single
        }
        return nil
    }

    /// The groups the sideloader actually signed with.
    ///
    /// `SecTaskCopyValueForEntitlement` answers only for the *running* signature,
    /// and a sideloaded build often carries a profile the app cannot see through
    /// it.  The profile itself is in the bundle as `embedded.mobileprovision` -
    /// a CMS blob with a plist inside - so it is read directly.  That is the only
    /// way to know what the sideloader granted, and it is what decides whether
    /// the app-group route can work at all.
    static func signedGroups() -> [String] {
        guard let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
              let raw = try? Data(contentsOf: url) else {
            return []
        }
        // The plist sits between the XML header and the closing tag.
        guard let start = raw.range(of: Data("<?xml".utf8)),
              let end = raw.range(of: Data("</plist>".utf8)) else {
            return []
        }
        // `raw[a..<b]` is a Data slice, and PropertyListSerialization wants a
        // Data, so it is copied into one.
        let slice = Data(raw[start.lowerBound..<end.upperBound])
        guard let plist = try? PropertyListSerialization.propertyList(
            from: slice, options: [], format: nil) as? [String: Any],
              let entitlements = plist["Entitlements"] as? [String: Any] else {
            return []
        }
        if let groups = entitlements[entitlement] as? [String] {
            return groups
        }
        if let single = entitlements[entitlement] as? String {
            return [single]
        }
        return []
    }

    /// Whether this build can use the class-7 strategy at all.
    static var isAvailable: Bool { identifier() != nil }
}

// ============================================================
// iDevicePro TEAM DEVELOPER (SHERZOD99)
// ============================================================
