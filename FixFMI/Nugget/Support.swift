// ============================================================
// iDevicePro TEAM
// DEVELOPER: SHERZOD99
// ============================================================

import Foundation

/// The app's error type.
///
/// The main app's version carries a lot of context for a run log; this one only
/// needs to be throwable and printable, because the only thing that can fail
/// here is one file write.
struct iDeviceProError: LocalizedError {
    let message: String

    init(_ message: String) {
        self.message = message
    }

    var errorDescription: String? { message }
}

/// Version comparison, for the AirLift floor.
///
/// `Airlift.isSupported` asks whether the device is new enough, and that is a
/// numeric comparison of dotted versions - not a string one, or "27.10" would
/// sort below "27.9".
enum TweakVersion {
    /// Compare two dotted versions.  Returns nil when either cannot be parsed.
    static func compare(_ lhs: String, _ rhs: String) -> Int? {
        func parts(_ value: String) -> [Int]? {
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return nil }
            let pieces = trimmed.split(separator: ".", omittingEmptySubsequences: false)
            var numbers: [Int] = []
            for piece in pieces {
                guard !piece.isEmpty, let number = Int(piece) else { return nil }
                numbers.append(number)
            }
            return numbers
        }
        guard let left = parts(lhs), let right = parts(rhs) else { return nil }
        let count = max(left.count, right.count)
        for index in 0..<count {
            let a = index < left.count ? left[index] : 0
            let b = index < right.count ? right[index] : 0
            if a != b { return a < b ? -1 : 1 }
        }
        return 0
    }
}

// ============================================================
// iDevicePro TEAM DEVELOPER (SHERZOD99)
// ============================================================
