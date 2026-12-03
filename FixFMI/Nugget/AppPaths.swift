// ============================================================
// iDevicePro TEAM
// DEVELOPER: SHERZOD99
// ============================================================

import Foundation

/// The on-device paths this app owns.
///
/// The main app keeps a dozen paths here - backup roots, poster-board scratch
/// space, template work directories.  This app needs one: the pairing record it
/// dials the escape with.  Everything else it writes goes to a temporary
/// directory that is deleted when the run ends.
enum AppPaths {
    /// `<Documents>/pairingfile.mobiledevicepairing` - the imported pairing file.
    ///
    /// The same name and the same directory the main app uses, so a record
    /// imported there is found here without a second import step.
    static let pairingFile = documents.appendingPathComponent("pairingfile.mobiledevicepairing")

    /// `<Documents>/hiddenaccount.log` - the run log, so a failure can be read back
    /// after the app is closed.
    static let appLog = documents.appendingPathComponent("hiddenaccount.log")

    /// The app's Documents directory.
    static var documents: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }
}

// ============================================================
// iDevicePro TEAM DEVELOPER (SHERZOD99)
// ============================================================
