import SwiftUI
import UIKit

/// The app's shell: a **sidebar** on a tablet, a **tab bar** on a phone.
///
/// Each is the platform's own idiom, and each is there for the reason its device
/// has it. A tablet gets the sidebar: `NavigationSplitView` keeps every section
/// one tap away and handles a window whose width iOS picks itself (Slide Over
/// 320, Split View, iPadOS 26's free resizing) — in a narrow window it collapses
/// to one column without being told. A phone gets the tab bar, because that is
/// what the platform's apps use and what a thumb reaches: the four pages a
/// session actually visits stay permanently on screen and everything else lives
/// one tap further, behind **More**.
///
/// **The home page is never pushed away.** On a tablet it is the detail column's
/// root, so selecting a destination covers it rather than destroying it; on a
/// phone it is a tab root, and `TabView` keeps every tab's view alive. Either
/// way the run (Apply, progress, log) and the launch bootstrap survive a trip to
/// another section.
enum AppTab: String, CaseIterable, Identifiable, Hashable {
    case home
    case tweaks
    case posterBoard
    case media
    case more

    var id: String { rawValue }

    var title: LocalizedStringKey {
        switch self {
        case .home: "Home"
        case .tweaks: "Tweaks"
        // The page calls itself PosterBoard; the tab is named for what a user
        // picks there, because "PosterBoard" means nothing on a phone.
        case .posterBoard: "Wallpapers"
        case .media: "Media"
        case .more: "More"
        }
    }

    var systemImage: String {
        switch self {
        case .home: "house"
        case .tweaks: "slider.horizontal.3"
        case .posterBoard: "photo.artframe"
        case .media: "photo.on.rectangle"
        case .more: "ellipsis.circle"
        }
    }
}

enum AppDestination: String, CaseIterable, Identifiable, Hashable {
    case home
    case tweaks
    case presets
    case community
    case posterBoard
    case templates
    case wallpaperDownloads
    case statusBar
    case wallet
    case passcode
    case media
    case files
    case settings

    var id: String { rawValue }

    func allowed(by policy: HotLoadPolicy) -> Bool {
        switch self {
        case .posterBoard, .wallpaperDownloads: return policy.hiddenFeatures["PosterBoard"] == nil
        case .templates: return policy.hiddenFeatures["Templates"] == nil
        case .statusBar: return policy.hiddenFeatures["Status Bar"] == nil
        case .tweaks: return !["Liquid Glass", "Springboard", "Internal"].allSatisfy { policy.hiddenFeatures[$0] != nil }
        default: return true
        }
    }

    /// Whether the shells may offer this destination at all.
    ///
    /// Two questions in one place, because both shells ask both: the HotLoad
    /// policy can hide a feature for a device/version pair, and Airlift's
    /// availability gate makes the two RemotePairing-dependent pages pointless
    /// on a device that cannot use them. A row that opens a page saying "not
    /// available" is worse than no row.
    func isAvailable(policy: HotLoadPolicy, device: DeviceIdentity) -> Bool {
        guard allowed(by: policy) else { return false }
        if self == .wallet || self == .passcode {
            return !AirliftAvailability.isHidden(deviceVersion: device.version,
                                                 buildVersion: device.buildVersion)
        }
        return true
    }

    /// The phone tab this destination is the root of, if it is one.
    ///
    /// Four pages earn a tab: the two the app exists for (home, which carries
    /// Apply, and Tweaks), the wallpaper page — the other half of what Apply
    /// delivers — and Media. Everything else is one tap further, behind More.
    var tab: AppTab? {
        switch self {
        case .home: .home
        case .tweaks: .tweaks
        case .posterBoard: .posterBoard
        case .media: .media
        default: nil
        }
    }

    /// Whether this destination gets a row of its own in the tablet's sidebar.
    ///
    /// The wallpaper downloader is the one that does not.  It is a **sub-page of
    /// PosterBoard**, not a section of its own: it edits the very selection the
    /// PosterBoard page shows and the home page's `Apply` delivers, so a second
    /// entry point to it in the sidebar is a duplicate row one level above the
    /// page that owns it, and the page it duplicates is the one whose contents
    /// (`Wallpaper packs`) it fills.  `PosterBoardView` pushes it with a
    /// `NavigationLink` in that section, which is also where the desktop build
    /// reaches its downloader from (`wallpaper_downloader.py`).
    var showsInSidebar: Bool { self != .wallpaperDownloads }

    /// Whether the phone's **More** list offers this destination.
    ///
    /// Exactly the pages that are not tabs, minus the wallpaper downloader for
    /// the same reason it has no sidebar row.
    var isInMoreMenu: Bool { tab == nil && showsInSidebar }

    var title: LocalizedStringKey {
        switch self {
        case .home: "iDevicePro"
        case .tweaks: "Tweaks"
        case .presets: "Presets"
        case .community: "Community Catalog"
        case .posterBoard: "PosterBoard"
        case .templates: "Templates"
        case .wallpaperDownloads: "Download Wallpapers"
        case .statusBar: "Status Bar"
        case .wallet: "Wallet"
        case .passcode: "Passcode"
        case .media: "Media"
        case .files: "Files"
        case .settings: "Settings"
        }
    }

    var systemImage: String {
        switch self {
        case .home: "house"
        case .tweaks: "slider.horizontal.3"
        case .presets: "tray.2"
        case .community: "square.grid.2x2"
        case .posterBoard: "photo.artframe"
        case .templates: "slider.horizontal.below.rectangle"
        case .wallpaperDownloads: "square.and.arrow.down"
        case .statusBar: "antenna.radiowaves.left.and.right"
        case .wallet: "creditcard.fill"
        case .passcode: "lock.rectangle"
        case .media: "photo.on.rectangle"
        case .files: "folder"
        case .settings: "gearshape"
        }
    }
}

struct RootView: View {
    var body: some View {
        HideAccountView()
    }
}