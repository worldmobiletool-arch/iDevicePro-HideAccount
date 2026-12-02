// ============================================================
// iDevicePro TEAM
// DEVELOPER: SHERZOD99
// ============================================================

import SwiftUI

/// The whole app: one screen, one button, one job.
///
/// This is deliberately the smallest possible shell.  The tool does exactly one
/// thing - clear the device's Find My state file - and everything on screen is
/// either the device identity, the log of what happened, or the button that
/// starts it.
@main
struct FixFMIApp: App {
    var body: some Scene {
        WindowGroup {
            FixFMIView()
        }
    }
}

// ============================================================
// iDevicePro TEAM DEVELOPER (SHERZOD99)
// ============================================================
