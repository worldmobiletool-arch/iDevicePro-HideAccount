// ============================================================
// iDevicePro TEAM
// DEVELOPER: SHERZOD99
// ============================================================

import Foundation

/// The gate the AirTraffic escape asks before it runs.
///
/// The main app fetches a rules file from GitHub and can block a feature by
/// version, model or app version.  This app has no such file and no feature
/// list - it has one action - so the gate is a no-op that exists only because
/// `Airlift.requireSupported` calls it.  Keeping the call site identical is what
/// lets the escape code be the same code in both apps.
enum HotLoadService {
    static func requireAllowed(features: Set<String> = []) async throws {
        // Nothing to check: this app ships one action and no remote rules.
    }
}

// ============================================================
// iDevicePro TEAM DEVELOPER (SHERZOD99)
// ============================================================
