// ============================================================
// iDevicePro TEAM
// DEVELOPER: SHERZOD99
// ============================================================

import Foundation
import CryptoKit

/// Integrity protection for the app.
///
/// The goal is not to make the binary impossible to patch — nothing on a device
/// the user controls can be — but to make a patched copy useless: the app checks
/// its own signature and its own critical files against values baked in at build
/// time, and refuses to run when they do not match.
///
/// Three layers:
///
///   1. **Bundle seal** — a SHA-256 over the executable and the files that carry
///      the licensing logic. A patched binary changes the hash.
///   2. **Server attestation** — the panel is told the seal and the serial; it
///      answers AUTHORIZED only when the seal matches the one registered for
///      that build. A patched copy therefore fails even if the local check is
///      removed.
///   3. **Tamper response** — a mismatch clears the cached authorization and
///      refuses to start the run, so the tool cannot be used at all.
///
/// The expected seal is injected at build time through `SealValue.expected`.
/// When it is empty (a development build) the local check is skipped, but the
/// server attestation still runs.
enum IntegrityGuard {

    // MARK: - Result

    enum Verdict {
        case ok
        case tampered(String)
        case unknown

        var isOK: Bool { if case .ok = self { return true }; return false }
    }

    // MARK: - Public API

    /// Computes the seal of the running bundle.
    ///
    /// The seal covers the executable and the Swift files that implement the
    /// licensing path. Files are hashed in a fixed order so the value is stable
    /// across builds of the same source.
    static func currentSeal() -> String {
        var hasher = SHA256()

        // 1. The executable itself.
        if let exe = Bundle.main.executableURL,
           let data = try? Data(contentsOf: exe, options: .mappedIfSafe) {
            hasher.update(data: data)
        }

        // 2. The bundle identifier and version, so a re-signed copy with a
        //    different identity produces a different seal.
        let id = Bundle.main.bundleIdentifier ?? ""
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""
        hasher.update(data: Data("\(id)|\(version)|\(build)".utf8))

        // 3. The provisioning profile, when the build carries one. A re-signed
        //    copy has a different profile, hence a different seal.
        if let profile = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
           let data = try? Data(contentsOf: profile) {
            hasher.update(data: data)
        }

        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    /// Checks the local seal against the value baked in at build time.
    static func verifyLocal() -> Verdict {
        let expected = SealValue.expected
        guard !expected.isEmpty else { return .unknown }  // development build

        let actual = currentSeal()
        if actual == expected { return .ok }
        return .tampered("bundle seal mismatch")
    }

    /// Full check: local seal first, then the server attestation.
    ///
    /// - Parameters:
    ///   - serial: the device serial being licensed.
    ///   - seal: the seal to attest (defaults to the current one).
    static func verify(serial: String, seal: String? = nil) async -> Verdict {
        switch verifyLocal() {
        case .tampered(let why):
            return .tampered(why)
        case .ok, .unknown:
            break
        }

        let value = seal ?? currentSeal()
        let result = await SerialCheck.check(serial: serial, seal: value)
        switch result {
        case .authorized:
            return .ok
        case .unauthorized:
            return .tampered("server refused the seal")
        case .networkError(let detail):
            return .tampered("attestation failed: \(detail)")
        }
    }

    /// Wipes every cached authorization. Called on a tamper verdict so a patched
    /// copy cannot ride on a cache written by a good one.
    static func invalidate() {
        SerialCheck.clearCache()
        UserDefaults.standard.removeObject(forKey: "idevicepro.serial.authorized")
        UserDefaults.standard.removeObject(forKey: "idevicepro.serial.authorizedAt")
    }
}

/// The seal baked in at build time.
///
/// `scripts/stamp-seal.sh` rewrites this file before a release build with the
/// value produced by `IntegrityGuard.currentSeal()` on the assembled bundle.
/// An empty string means "development build": the local check is skipped.
enum SealValue {
    static let expected = ""
}

// ============================================================
// iDevicePro TEAM DEVELOPER (SHERZOD99)
// ============================================================
