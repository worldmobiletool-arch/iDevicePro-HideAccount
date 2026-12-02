// ============================================================
// iDevicePro TEAM
// DEVELOPER: SHERZOD99
// ============================================================

import Foundation
import Minimuxer

/// The device facts the AirLift floor needs.
///
/// `Airlift.isSupported` asks two questions - which iOS version, and which
/// build - and both come from lockdown.  The main app also polls these for its
/// header and its tweak registry; this app reads them once per run, because the
/// only thing that depends on them is whether the escape may be attempted.
struct DeviceIdentity: Equatable, Sendable {
    /// Lockdown `ProductVersion`, e.g. `27.2.1`.
    let version: String
    /// Lockdown `ProductType`, e.g. `iPhone14,3`.
    let productType: String
    /// Lockdown build distinguishes betas that share the same ProductVersion.
    var buildVersion: String = ""

    var isIPhone: Bool { productType.hasPrefix("iPhone") }

    var describe: String {
        if productType.isEmpty && version.isEmpty { return "unknown device" }
        if productType.isEmpty { return "iOS \(version)" }
        if version.isEmpty { return productType }
        return "\(productType) / iOS \(version)"
    }

    /// Used when the read fails.  An empty version deliberately *disables* the
    /// version bounds rather than failing them, so a device we cannot identify
    /// is not refused for the wrong reason.
    static let unknown = DeviceIdentity(version: "", productType: "")

    static func read() async -> DeviceIdentity {
        guard let gateway = Minimuxer.shared().ideviceGateway else { return .unknown }
        let version = ((try? await gateway.getLockdownValue(key: "ProductVersion")) ?? nil) ?? ""
        let productType = ((try? await gateway.getLockdownValue(key: "ProductType")) ?? nil) ?? ""
        let build = ((try? await gateway.getLockdownValue(key: "BuildVersion")) ?? nil) ?? ""
        return DeviceIdentity(version: version, productType: productType, buildVersion: build)
    }
}

// ============================================================
// iDevicePro TEAM DEVELOPER (SHERZOD99)
// ============================================================
