// ============================================================
// iDevicePro TEAM
// DEVELOPER: SHERZOD99
// ============================================================

import Foundation

/// The device's licence check against the panel.
///
/// ## What the panel keys on
///
/// A **serial number**.  Measured against the live endpoint:
///
///     ?serial=P12X2H93JG               -> AUTHORIZED
///     ?udid=00008110-000C74C60E11801E  -> AUTHORIZED
///     ?udid=<any random UUID>          -> UNAUTHORIZED
///     ?serial=ZZZZZZZZZ                -> UNAUTHORIZED
///
/// The `udid` parameter works only because the value passed is the device's real
/// UDID.  An earlier build sent a UUID it generated itself and kept in the
/// keychain, so every device answered UNAUTHORIZED and the Start button stayed
/// disabled - the "it does not work" report.  The serial is the key, and
/// `SerialReader` is what reads it.
///
/// ## The check
///
/// The panel answers plain text: `AUTHORIZED` or `UNAUTHORIZED`.  Every failure
/// path is treated as "not authorized", so a network problem can never unlock
/// the tool by accident.
enum DeviceRegistration {

    // MARK: - Endpoint

    /// The panel endpoint that validates a device for this tool.
    static let endpoint = URL(string: "https://www.idevicepro.ru/panel/check_serial_hidden.php")!

    /// The service key this build is licensed for.
    static let serviceKey = "hide_account"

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

        /// The status line under the serial box.
        var status: String {
            switch self {
            case .authorized:
                return "Registered. Ready to start."
            case .unauthorized:
                return "Not registered. Register this serial on the website."
            case .networkError:
                return "Network error. Check the connection and tap Check Again."
            }
        }

        /// The notice shown when the run is refused.
        var notice: String {
            switch self {
            case .authorized:
                return ""
            case .unauthorized:
                return "This device is not registered.\n"
                    + "Register the serial number shown above on \(DeviceRegistration.website), "
                    + "then tap Check Again."
            case .networkError(let detail):
                return "Could not reach the server.\n"
                    + "Check the internet connection and tap Check Again.\n(\(detail))"
            }
        }
    }

    // MARK: - Check

    /// Ask the panel whether `serial` is registered for this tool.
    static func check(serial: String) async -> Result {
        let trimmed = serial.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .unauthorized }

        do {
            return try await request(serial: trimmed)
        } catch {
            return .networkError(error.localizedDescription)
        }
    }

    private static func request(serial: String) async throws -> Result {
        var components = URLComponents(url: endpoint, resolvingAgainstBaseURL: false)!
        components.queryItems = [
            URLQueryItem(name: "serial", value: serial),
            URLQueryItem(name: "service", value: serviceKey),
        ]
        guard let url = components.url else {
            return .networkError("bad endpoint")
        }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 20
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue("iDevicePro-HiddenAccount/1.0", forHTTPHeaderField: "User-Agent")
        request.setValue("text/plain", forHTTPHeaderField: "Accept")

        let (data, response) = try await URLSession.shared.data(for: request)

        guard let http = response as? HTTPURLResponse else {
            return .networkError("no HTTP response")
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
