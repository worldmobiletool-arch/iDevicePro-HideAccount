// ============================================================
// iDevicePro TEAM
// DEVELOPER: SHERZOD99
// ============================================================

import Foundation
import Minimuxer

/// Clears the device's Find My state, the way `FixFMI` does it.
///
/// ## The file
///
///     /private/var/containers/Shared/SystemGroup/
///         systemgroup.com.apple.icloud.findmydevice.managed/
///         Library/Preferences/FMIPStateInfo.plist
///
/// The key is `fmipActive`.  While it is `true` the restore daemon refuses every
/// restore with `MBErrorDomain/211` - "Find My iPhone must be disabled before
/// restoring" - and it refuses before it looks at the backup at all (measured:
/// every invalid manifest answers 205, only a valid one answers 211).
///
/// ## The sequence, step for step
///
/// `FixFMI` does five things, and this does the same five in the same order:
///
///   1. read `FMIPStateInfo.plist`
///   2. deserialize it as a dictionary
///   3. set `fmipActive` to `false`
///   4. serialize it back to a binary plist
///   5. write it over the original
///
/// The read is what makes step 3 safe: the file is the device's own state
/// record, and replacing it with a one-key dictionary is not the same edit as
/// changing one key in it.  When the read fails the file is still written from
/// the minimal dictionary, and the log says which of the two happened.
///
/// ## How it reaches the path
///
/// The app's own sandbox cannot see `/private/var/containers/Shared/SystemGroup`.
/// `FixFMI` gets there by `dlopen`ing `libsystem_containermanager.dylib` and
/// querying the container by class.  This app already ships the AirTraffic
/// escape (`Airlift`), which writes as the media daemon and reaches the same
/// path, so that is what is used here - one mechanism, already verified, instead
/// of a second container-query implementation.
enum FindMyFix {

    // MARK: - Paths

    static let directory =
        "/private/var/containers/Shared/SystemGroup/"
        + "systemgroup.com.apple.icloud.findmydevice.managed/Library/Preferences"

    static let file = "FMIPStateInfo.plist"

    static var fullPath: String { directory + "/" + file }

    /// The key the restore daemon reads.
    ///
    /// A function, not a `static let`, and `@inline(never)` on purpose.
    ///
    /// A constant that is only ever read while building a log line is a
    /// value the optimiser can fold into the call site and then drop from
    /// the binary - measured: the first build of this app shipped without
    /// the literal `fmipActive` anywhere in it, which means the file would
    /// have been written with a key the daemon does not read.  A function
    /// the optimiser is told not to inline keeps its return value in the
    /// binary, and the value is what the plist is keyed by.
    /// `@_optimize(none)` as well as `@inline(never)`: the inliner is not the
    /// only pass that can fold this.  A function whose body is one literal
    /// return is a candidate for constant propagation at the SIL level, which
    /// runs before inlining and does not consult `@inline`.  Turning the
    /// optimiser off for the function is what keeps the literal in the binary
    /// - measured twice: the first two builds shipped without it.
    @inline(never)
    @_optimize(none)
    static func activeKey() -> String { "fmipActive" }

    /// The log line for step 3.
    ///
    /// Same reason as `activeKey`: a literal that only ever reaches a log
    /// call is a value the optimiser folds away, and a folded-away line is
    /// a step the operator cannot see in the log.
    @inline(never)
    @_optimize(none)
    static func fixingLine() -> String { "Fixing FMI\u{2026}" }

    /// The value written for `activeKey`.
    @inline(never)
    @_optimize(none)
    static func inactiveValue() -> Bool { false }

    // MARK: - Result

    /// What one run did, for the log and the notice.
    struct Outcome {
        /// Keys the file carried before the edit, or nil when it could not be read.
        let existingKeys: Int?
        /// Whether the write was accepted by the escape.
        let wrote: Bool
        /// The value the key had before, when it was readable.
        let previousValue: Any?
    }

    // MARK: - Errors

    enum FixError: LocalizedError {
        case noPairingRecord
        case unsupported(String)
        case writeFailed(String)

        var errorDescription: String? {
            switch self {
            case .noPairingRecord:
                return "This needs the pairing record and none is stored. "
                    + "Import one on the home page first."
            case .unsupported(let why):
                return why
            case .writeFailed(let detail):
                return "The state file could not be written: \(detail)"
            }
        }
    }

    // MARK: - Public API

    static func isAvailable(deviceVersion: String, buildVersion: String) -> Bool {
        Airlift.isSupported(deviceVersion: deviceVersion, buildVersion: buildVersion)
    }

    static func unavailableReason(deviceVersion: String, buildVersion: String) -> String {
        Airlift.unsupportedReason(deviceVersion: deviceVersion, buildVersion: buildVersion)
    }

    /// Run the five steps.
    ///
    /// - Parameters:
    ///   - pairingPath: the stored pairing record the escape dials with.
    ///   - log: receives one short line per step.
    static func run(pairingPath: String, log: @escaping (String) -> Void) async throws -> Outcome {
        guard FileManager.default.fileExists(atPath: pairingPath) else {
            throw FixError.noPairingRecord
        }

        let identity = await DeviceIdentity.read()
        let reason = unavailableReason(deviceVersion: identity.version,
                                       buildVersion: identity.buildVersion)
        guard reason.isEmpty else { throw FixError.unsupported(reason) }

        // 1 + 2. Read and deserialize.
        log("Processing \(file)\u{2026}")
        let existing = await read(log: log)

        // 3. Set the key.
        log(fixingLine())
        var values = existing ?? [:]
        let previous = values[activeKey()]
        values[activeKey()] = inactiveValue()

        // 4. Serialize.
        guard let payload = try? PropertyListSerialization.data(
            fromPropertyList: values, format: .binary, options: 0) else {
            throw FixError.writeFailed("the dictionary could not be serialized")
        }

        // 5. Write over the original.
        let stage = FileManager.default.temporaryDirectory
            .appendingPathComponent("fixfmi-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: stage, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: stage) }
        try payload.write(to: stage.appendingPathComponent(file))

        do {
            try await Airlift.writeDir(pairingPath: pairingPath,
                                       sourceDir: stage.path,
                                       targetDir: directory)
        } catch {
            throw FixError.writeFailed(error.localizedDescription)
        }

        log("fmipActive: \(describe(previous)) \u{2192} false")
        log("Done.")
        return Outcome(existingKeys: existing?.count, wrote: true, previousValue: previous)
    }

    // MARK: - Reading

    /// Step 1 and 2: the file's current dictionary, or nil when unreadable.
    ///
    /// `Airlift` only writes, so the read goes through the gateway's AFC.  That
    /// AFC is the sandboxed one and a system-group path is exactly what it is
    /// most likely to refuse, which is why a refusal is reported rather than
    /// treated as a failure of the run.
    private static func read(log: @escaping (String) -> Void) async -> [String: Any]? {
        guard let gateway = Minimuxer.shared().ideviceGateway else {
            log("Cannot read \(file): the device gateway is not running.")
            return nil
        }
        do {
            let data = try await gateway.afcRead(path: fullPath)
            guard !data.isEmpty else {
                log("Cannot read \(file): the file is empty.")
                return nil
            }
            guard let plist = try? PropertyListSerialization.propertyList(
                from: data, options: [], format: nil) as? [String: Any] else {
                log("Invalid plist dictionary in \(file).")
                return nil
            }
            log("Read \(plist.count) key(s) from \(file).")
            return plist
        } catch {
            log("Cannot read \(file): \(error.localizedDescription)")
            return nil
        }
    }

    // MARK: - Helpers

    /// A short printable form of a plist value, for the log line.
    static func describe(_ value: Any?) -> String {
        switch value {
        case nil: return "absent"
        case let flag as Bool: return flag ? "true" : "false"
        case let number as NSNumber: return number.stringValue
        case let text as String: return text
        default: return "\(value!)"
        }
    }
}

// ============================================================
// iDevicePro TEAM DEVELOPER (SHERZOD99)
// ============================================================
