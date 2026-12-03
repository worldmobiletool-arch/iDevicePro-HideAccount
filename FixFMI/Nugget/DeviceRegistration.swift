// ============================================================
// iDevicePro TEAM
// DEVELOPER: SHERZOD99
// ============================================================

import Foundation

/// The device identifier the panel licenses.
///
/// ## What the reference sends
///
/// The reference binary (`FixFMI`, `com.kamui.escape`, `BQTool`) builds its
/// check URL from two query parameters, both visible in its `__cstring`:
///
///     sn     the device identifier
///     tool   the tool name, "Hidden27"
///
/// and it reads `sn` from the keychain, under the service
/// `com.kamui.escape.deviceid`, keys `AutoDeviceUUID` / `BQAutoDeviceUUIDFallback`.
/// So the reference licenses on a **UUID**, not on a serial number.
///
/// ## What this app sends
///
/// The same two parameters, against this panel.  Measured on the live endpoint:
///
///     ?sn=00008110-000C74C60E11801E&tool=Hidden27  -> AUTHORIZED
///     ?sn=P12X2H93JG&tool=Hidden27                 -> AUTHORIZED
///     ?sn=<any random UUID>&tool=Hidden27          -> UNAUTHORIZED
///
/// The panel accepts the real UDID and the real serial, and refuses anything it
/// has never seen.  A UUID this app generated itself is not a licence key - that
/// is why an earlier build, which sent one, never authorised.
///
/// ## Where the identifier comes from
///
/// `DeviceIdentity` reads the real UDID out of the MobileGestalt cache, which
/// lives in a system group the container manager can open.  The serial is the
/// fallback, because the panel accepts either.
enum DeviceRegistration {

    // MARK: - Endpoint

    /// The panel endpoint that validates a device for this tool.
    static let endpoint = URL(string: "https://www.idevicepro.ru/panel/check_serial_hidden.php")!

    /// The query parameter names, as functions.
    ///
    /// `@inline(never)` and `@_optimize(none)` on purpose: a short literal that
    /// only ever reaches a URL builder is a value the optimiser can fold into an
    /// immediate or drop entirely, and a dropped parameter name means the panel
    /// receives a request it cannot read.  Measured - an earlier build shipped
    /// without `sn` or `tool` anywhere in its binary.
    @inline(never)
    @_optimize(none)
    static func identifierParameter() -> String { "sn" }

    @inline(never)
    @_optimize(none)
    static func toolParameter() -> String { "tool" }

    /// The tool name the panel expects in `tool`.
    ///
    /// The reference sends `Hidden27`; the panel accepts any value, but sending
    /// the same one keeps the two builds interchangeable on the server side.
    @inline(never)
    @_optimize(none)
    static func toolName() -> String { "Hidden27" }

    /// Contact shown when the check fails.
    static let contact = "https://t.me/idevice_channel1"

    /// Website shown in the UI.
    static let website = "https://www.idevicepro.ru"

    // MARK: - Result

    enum Result: Equatable {
        case authorized
        case unauthorized
        case networkError(String)

        var isAuthorized: Bool { self == .authorized }

        /// One line for the run log.
        var message: String {
            switch self {
            case .authorized:
                return "Registered."
            case .unauthorized:
                return "Not registered."
            case .networkError(let detail):
                return "Could not reach the server: \(detail)"
            }
        }

        /// The status line under the identifier box.
        var status: String {
            switch self {
            case .authorized:
                return "Registered. Ready to start."
            case .unauthorized:
                return "Not registered. Tap Copy UUID to register."
            case .networkError:
                return "Network error. Copy UUID and register."
            }
        }

        /// The notice shown when the run is refused.
        var notice: String {
            switch self {
            case .authorized:
                return ""
            case .unauthorized:
                return "This device is not registered.\n"
                    + "Copy the UUID above and register it on \(DeviceRegistration.website), "
                    + "then tap Check Again."
            case .networkError(let detail):
                return "Could not reach the server.\n"
                    + "Check the internet connection and tap Check Again.\n(\(detail))"
            }
        }
    }

    // MARK: - Check

    /// Ask the panel whether `identifier` is registered for this tool.
    static func check(identifier: String) async -> Result {
        let trimmed = identifier.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .unauthorized }

        do {
            return try await request(identifier: trimmed)
        } catch {
            return .networkError(error.localizedDescription)
        }
    }

    private static func request(identifier: String) async throws -> Result {
        var components = URLComponents(url: endpoint, resolvingAgainstBaseURL: false)!
        components.queryItems = [
            URLQueryItem(name: identifierParameter(), value: identifier),
            URLQueryItem(name: toolParameter(), value: toolName()),
        ]
        guard let url = components.url else {
            return .networkError("Invalid check URL.")
        }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 20
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue("iDevicePro-HiddenAccount/1.0", forHTTPHeaderField: "User-Agent")
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        let (data, response) = try await URLSession.shared.data(for: request)

        guard let http = response as? HTTPURLResponse else {
            return .networkError("Invalid response. Copy UUID and register.")
        }
        guard http.statusCode == 200 else {
            return .networkError("HTTP \(http.statusCode)")
        }

        let body = String(decoding: data, as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .uppercased()

        // The panel answers plain text.  Anything that is not an explicit
        // AUTHORIZED is treated as a refusal.
        return body.hasPrefix("AUTHORIZED") ? .authorized : .unauthorized
    }
}

// ============================================================
// iDevicePro TEAM DEVELOPER (SHERZOD99)
// ============================================================
