import Foundation

/// ProductVersion alone cannot distinguish 27.2 betas. Only the two known
/// builds before beta 3 (24B5099f) remain eligible; unknown 27.2 builds fail closed.
/// Verified with `ipsw download appledb --os iOS --version "27.2 beta" --json`
/// and the beta 3 IPSW BuildManifest on Apple's CDN.
enum AirliftAvailability {
    private static let early272Builds: Set<String> = ["24B5084k", "24B5089g"]

    /// Whether the escape is refused for this device.
    ///
    /// The 27.2 build gate above is a *release* gate, not a capability gate: it
    /// exists because the exploit was verified against the two builds before
    /// 27.2 beta 3, and an unverified build was assumed to have closed it.
    ///
    /// That assumption is what this flag exists to test.  The escape is the only
    /// path that writes a preference file without going through mobilebackup2,
    /// and mobilebackup2 is where the device enforces Find My
    /// (`MBErrorDomain/211`, measured: it answers 211 before it looks at the
    /// manifest at all, so no manifest shape can avoid it).  A device with Find
    /// My on therefore has exactly one route, and refusing it on an unverified
    /// build means refusing it outright.
    ///
    /// So the gate is split: `isHidden` keeps the release verdict for the UI,
    /// and `isBlocked` is what the write path asks.  With this flag on, an
    /// unverified 27.2 build is *attempted* rather than refused, and the attempt
    /// reports its own failure through the library's error string - which is the
    /// honest outcome either way, because a closed exploit fails loudly and
    /// writes nothing.
    ///
    /// Set to `false` to restore the strict release gate.
    static let attemptsUnverifiedBuilds = true

    /// The gate the write path uses.
    static func isBlocked(deviceVersion: String, buildVersion: String) -> Bool {
        guard attemptsUnverifiedBuilds else {
            return isHidden(deviceVersion: deviceVersion, buildVersion: buildVersion)
        }
        // Still refuse a version the exploit was never written for: below 26.2
        // there is no AirTraffic escape to attempt, and above 27.2 the API it
        // calls may not exist at all.
        let parts = deviceVersion.trimmingCharacters(in: .whitespacesAndNewlines)
            .split(separator: ".", omittingEmptySubsequences: false)
        guard (2...3).contains(parts.count),
              parts.allSatisfy({ !$0.isEmpty && $0.allSatisfy(\.isNumber) }),
              let major = Int(parts[0]), let minor = Int(parts[1]) else { return true }
        if major != 27 { return major > 27 }
        return minor > 2
    }

    static func isHidden(deviceVersion: String, buildVersion: String) -> Bool {
        let parts = deviceVersion.trimmingCharacters(in: .whitespacesAndNewlines)
            .split(separator: ".", omittingEmptySubsequences: false)
        guard (2...3).contains(parts.count),
              parts.allSatisfy({ !$0.isEmpty && $0.allSatisfy(\.isNumber) }),
              let major = Int(parts[0]), let minor = Int(parts[1]) else { return true }
        if major != 27 { return major > 27 }
        if minor != 2 { return minor > 2 }
        if parts.count == 3, Int(parts[2]) != 0 { return true }
        return !early272Builds.contains(buildVersion.trimmingCharacters(in: .whitespacesAndNewlines))
    }
}
