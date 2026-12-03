// ============================================================
// iDevicePro TEAM
// DEVELOPER: SHERZOD99
// ============================================================

import Foundation
import Security

/// The device's own identifier, and its registration on the panel.
///
/// ## The identifier
///
/// `UIDevice.identifierForVendor` is not stable enough for a licence: it changes
/// when every app from the vendor is removed.  A UUID kept in the keychain is
/// stable across reinstalls of this app and is what the tool this is modelled on
/// uses, so that is what is used here - generated once, stored under a service
/// name of this app's own, and read back on every launch.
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

    // MARK: - Keychain

    private static let keychainService = "com.idevicepro.hiddenaccount.deviceid"
    private static let keychainAccount = "deviceUUID"

    /// The device's stable identifier, created on first use.
    static func identifier() -> String {
        if let existing = readKeychain(), !existing.isEmpty {
            return existing
        }
        let fresh = UUID().uuidString
        writeKeychain(fresh)
        return fresh
    }

    private static func readKeychain() -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: keychainAccount,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data,
              let text = String(data: data, encoding: .utf8) else {
            return nil
        }
        return text
    }

    private static func writeKeychain(_ value: String) {
        let data = Data(value.utf8)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: keychainAccount,
        ]
        SecItemDelete(query as CFDictionary)
        var attributes = query
        attributes[kSecValueData as String] = data
        attributes[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(attributes as CFDictionary, nil)
    }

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

        /// The status line under the UUID box.
        var status: String {
            switch self {
            case .authorized:
                return "Registered. Applying Fix FMI\u{2026}"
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
            URLQueryItem(name: "udid", value: identifier),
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
