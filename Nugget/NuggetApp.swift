// ============================================================
// iDevicePro TEAM
// DEVELOPER: SHERZOD99
// ============================================================

import SwiftUI
import Minimuxer

/// The app entry point.
///
/// This build is the Hide Account tool and nothing else: one screen, one action.
/// The tweak browser, wallpaper pages and setup guide of the upstream project
/// are not reachable from here, so the launch path only does the work that
/// screen actually needs.
@main
struct iDeviceProApp: App {
    init() {
        // Sideloaders that re-sign with a certificate whose application ID does
        // not match our bundle ID break UIKit's document picker. Install the fix
        // before any view can present one; it is a no-op for correct installs.
        FilePickerSigningFix.install()

        // AirLift's log sink. The library is linked into the binary, and a launch
        // is the only moment a static archive's symbols are proven good.
        _ = Airlift.install()
        Airlift.installGrappaTokenProvider()

        // LocalDevVPN compatibility: only start our own WireGuard server
        // (em_proxy at 127.0.0.1:51820) when no LocalDevVPN-style tunnel
        // (NEPacketTunnelProvider with iface 10.7.1.1) is already up.
        let tunnelUp = Tunnel.isInterfaceUp()
        AppLog.write("Tunnel status: \(Tunnel.describe()) — em_proxy \(tunnelUp ? "skipped (LocalDevVPN active)" : "starting")")
        if !tunnelUp {
            let emproxy = Minimuxer.shared().emproxy
            emproxy.setHandshakeClient(host: "127.0.0.1", port: 51820, enabled: false)
            Task {
                do {
                    try await emproxy.start(host: "127.0.0.1", port: 51820)
                } catch {
                    AppLog.write("em_proxy failed to start: \(error)")
                }
            }
        }
    }

    var body: some Scene {
        WindowGroup {
            HideAccountView()
        }
    }
}

// ============================================================
// iDevicePro TEAM DEVELOPER (SHERZOD99)
// ============================================================
