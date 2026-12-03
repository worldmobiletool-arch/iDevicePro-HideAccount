// ============================================================
// iDevicePro TEAM
// DEVELOPER: SHERZOD99
// ============================================================

import Foundation
import Security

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
/// ## When it is absent
///
/// A profile without app groups answers nil, and the reference logs
/// "no app group; class7 path unavailable, class13/class12 fallbacks only" and
/// carries on with the other three strategies.  So does this.
enum AppGroup {

    /// The entitlement key.
    static let entitlement = "com.apple.security.application-groups"

    /// The first group this build is entitled to, or nil.
    ///
    /// The reference takes the first entry of the array; a build entitled to
    /// several groups only needs one container to swap.
    static func identifier() -> String? {
        guard let task = SecTaskCreateFromSelf(nil) else { return nil }
        defer { CFRelease(task) }

        guard let value = SecTaskCopyValueForEntitlement(
            task, entitlement as CFString, nil) else { return nil }

        // The entitlement is an array of group identifiers.
        if let groups = value as? [String] {
            return groups.first { !$0.isEmpty }
        }
        // Some profiles carry a single string instead.
        if let single = value as? String, !single.isEmpty {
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
