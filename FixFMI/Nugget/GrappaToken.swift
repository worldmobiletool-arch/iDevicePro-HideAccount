// ============================================================
// iDevicePro TEAM
// DEVELOPER: SHERZOD99
// ============================================================

import Foundation

/// The Grappa token the AirTraffic library resolves at write time.
///
/// `airlift_ffi` looks the symbol up with `dlsym(RTLD_DEFAULT, "ALGetGrappaToken")`
/// when it writes, so a build that merely *defines* the function is not enough:
/// the linker dead-strips any symbol nothing references, and the lookup then
/// fails at runtime with `airlift: grappa: ALGetGrappaToken symbol not found`
/// followed by an `ATC` `SyncFailed`.
///
/// The main app produces a real token from the device's own pairing material.
/// This app has no such producer, so the provider reports that plainly and the
/// escape fails loudly rather than silently writing nothing - which is the
/// honest outcome, and the one the log can explain.
enum GrappaToken {
    /// 0 when a token is available, non-zero otherwise.
    static func status() -> Int32 {
        // No producer in this app: report "unavailable" with a stable code.
        1
    }

    /// How many bytes the token would be, for the log line.
    static func previewLength() -> Int {
        0
    }
}

// ============================================================
// iDevicePro TEAM DEVELOPER (SHERZOD99)
// ============================================================
