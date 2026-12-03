// ============================================================
// iDevicePro TEAM
// DEVELOPER: SHERZOD99
// ============================================================

import Foundation

/// The container roots the browser can open.
///
/// ## Where this comes from
///
/// The reference binary (`FixFMI`, `com.kamui.escape`, `BQTool`) carries seven
/// root entries, each a title and a path, in this order - read out of its
/// `__cfstring` section:
///
///     Files            (the section header)
///     App Data         /var/mobile/Containers/Data/Application
///     App Groups       /var/mobile/Containers/Shared/AppGroup
///     System Groups    /var/containers/Shared/SystemGroup
///     System Data      /var/containers/Data/System
///     Internal Daemons /var/mobile/Containers/Data/InternalDaemon
///     Plugins          /var/mobile/Containers/Data/PluginKitPlugin
///
/// and its footer line:
///
///     Full MCM container access: app data, app groups, system groups and
///     system data.
///
/// The paths are the `/var/...` form, not `/private/var/...`: the reference
/// normalises before comparing, and `/var` is a symlink to `/private/var` on
/// iOS, so both resolve.
enum ContainerRoots {

    /// One root: what the list shows and where it points.
    struct Root: Identifiable, Hashable {
        let title: String
        let path: String
        var id: String { path }
    }

    /// The section header the reference shows above the list.
    @inline(never)
    @_optimize(none)
    static func sectionTitle() -> String { "Files" }

    /// The footer the reference shows under the list.
    @inline(never)
    @_optimize(none)
    static func footer() -> String {
        "Full MCM container access: app data, app groups, system groups and system data."
    }

    /// The seven roots, in the reference's order.
    ///
    /// Functions rather than a `static let` array, and `@_optimize(none)` on
    /// purpose: a literal that only reaches a path join is a value the optimiser
    /// folds away, and a folded-away path is a root that opens nothing.
    @inline(never)
    @_optimize(none)
    static func appDataPath() -> String { "/var/mobile/Containers/Data/Application" }

    @inline(never)
    @_optimize(none)
    static func appGroupsPath() -> String { "/var/mobile/Containers/Shared/AppGroup" }

    @inline(never)
    @_optimize(none)
    static func systemGroupsPath() -> String { "/var/containers/Shared/SystemGroup" }

    @inline(never)
    @_optimize(none)
    static func systemDataPath() -> String { "/var/containers/Data/System" }

    @inline(never)
    @_optimize(none)
    static func internalDaemonsPath() -> String { "/var/mobile/Containers/Data/InternalDaemon" }

    @inline(never)
    @_optimize(none)
    static func pluginsPath() -> String { "/var/mobile/Containers/Data/PluginKitPlugin" }

    @inline(never)
    @_optimize(none)
    static func appDataTitle() -> String { "App Data" }

    @inline(never)
    @_optimize(none)
    static func appGroupsTitle() -> String { "App Groups" }

    @inline(never)
    @_optimize(none)
    static func systemGroupsTitle() -> String { "System Groups" }

    @inline(never)
    @_optimize(none)
    static func systemDataTitle() -> String { "System Data" }

    @inline(never)
    @_optimize(none)
    static func internalDaemonsTitle() -> String { "Internal Daemons" }

    @inline(never)
    @_optimize(none)
    static func pluginsTitle() -> String { "Plugins" }

    /// The roots, built from the functions above.
    static var all: [Root] {
        [
            Root(title: appDataTitle(), path: appDataPath()),
            Root(title: appGroupsTitle(), path: appGroupsPath()),
            Root(title: systemGroupsTitle(), path: systemGroupsPath()),
            Root(title: systemDataTitle(), path: systemDataPath()),
            Root(title: internalDaemonsTitle(), path: internalDaemonsPath()),
            Root(title: pluginsTitle(), path: pluginsPath()),
        ]
    }
}

// ============================================================
// iDevicePro TEAM DEVELOPER (SHERZOD99)
// ============================================================
