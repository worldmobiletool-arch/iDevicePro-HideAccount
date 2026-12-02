// ============================================================
// iDevicePro TEAM
// DEVELOPER: SHERZOD99
// ============================================================

import Foundation

/// Serial-number licensing against the iDevicePro panel.
///
/// The panel answers plain text: `AUTHORIZED` or `UNAUTHORIZED`. Every failure
/// path is treated as "not authorized", so a network problem can never unlock
/// the tool by accident.
enum SerialCheck {

    // MARK: - Endpoint

    /// Panel endpoint that validates a device serial for this tool.
    static let endpoint = URL(string: "https://www.idevicepro.ru/panel/check_serial_hidden.php")!

    /// Service key this build is licensed for.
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

        /// Message shown in the run log.
        var message: String {
            switch self {
            case .authorized:
                return "Serial number authorized."
            case .unauthorized:
                return "This device is not registered. Contact \(SerialCheck.contact)"
            case .networkError(let detail):
                return "Could not reach the license server: \(detail)"
            }
        }

        /// The panel notice, shown under the button when the run is refused.
        ///
        /// Separate from `message` because the two have different jobs: the log
        /// line is one sentence, the notice is what the operator reads when the
        /// run stops and has to say what to DO about it.  A network failure is
        /// not a registration problem, so it must not send them to the site to
        /// buy a registration they may already have.
        var notice: String {
            switch self {
            case .authorized:
                return ""
            case .unauthorized:
                return "This device is not registered.\n"
                    + "Register the serial number on \(SerialCheck.website)\n"
                    + "or contact \(SerialCheck.contact)"
            case .networkError(let detail):
                return "Could not reach the license server.\n"
                    + "Check the internet connection and try again.\n(\(detail))"
            }
        }
    }

    // MARK: - Cache

    private static let cacheKey = "idevicepro.serial.authorized"
    private static let cacheDateKey = "idevicepro.serial.authorizedAt"

    /// How long a successful check stays valid without asking again. Short, so a
    /// revoked device stops working quickly.
    private static let cacheLifetime: TimeInterval = 30 * 60

    // MARK: - Public API

    /// Checks `serial` against the panel.
    ///
    /// - Parameters:
    ///   - serial: the device serial number to validate.
    ///   - useCache: when true, a recent successful result is reused.
    static func check(serial: String, useCache: Bool = true) async -> Result {
        let trimmed = serial.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return .unauthorized
        }

        if useCache, let cached = cachedResult(for: trimmed) {
            return cached
        }

        do {
            let result = try await request(serial: trimmed)
            if result.isAuthorized {
                storeCache(for: trimmed)
            } else {
                clearCache()
            }
            return result
        } catch {
            return .networkError(error.localizedDescription)
        }
    }

    /// Clears the cached authorization.
    static func clearCache() {
        let defaults = UserDefaults.standard
        defaults.removeObject(forKey: cacheKey)
        defaults.removeObject(forKey: cacheDateKey)
    }

    // MARK: - Request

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
        request.setValue("iDevicePro-HideAccount/1.0", forHTTPHeaderField: "User-Agent")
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

        // The panel answers plain text. Anything that is not an explicit
        // AUTHORIZED is treated as a refusal.
        if body.hasPrefix("AUTHORIZED") {
            return .authorized
        }
        return .unauthorized
    }

    // MARK: - Cache helpers

    private static func cachedResult(for serial: String) -> Result? {
        let defaults = UserDefaults.standard
        guard let stored = defaults.string(forKey: cacheKey), stored == serial else { return nil }
        let stamp = defaults.double(forKey: cacheDateKey)
        guard stamp > 0, Date().timeIntervalSince1970 - stamp < cacheLifetime else { return nil }
        return .authorized
    }

    private static func storeCache(for serial: String) {
        let defaults = UserDefaults.standard
        defaults.set(serial, forKey: cacheKey)
        defaults.set(Date().timeIntervalSince1970, forKey: cacheDateKey)
    }
}

// ============================================================
// iDevicePro TEAM DEVELOPER (SHERZOD99)
// ============================================================
