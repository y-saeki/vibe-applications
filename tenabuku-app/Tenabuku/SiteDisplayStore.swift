import Foundation
import Observation
import PageDisplay
import os

/// The zooms the browser starts pages at, and how it shows each site: a zoom of
/// its own, and whether to ask for the pages made for desktop browsers. Kept
/// in UserDefaults, like the shelf settings.
///
/// Shared rather than handed down the view tree, because the page preloader
/// and the browser's model, which are not views, read it as pages load.
@MainActor
@Observable
final class SiteDisplayStore {
    static let shared = SiteDisplayStore()

    private(set) var preferences: SiteDisplayPreferences

    @ObservationIgnored private let defaults: UserDefaults
    private static let key = "siteDisplayPreferences"
    private static let logger = Logger(subsystem: "io.github.y-saeki.tenabuku", category: "site-display")

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let data = defaults.data(forKey: Self.key) {
            do {
                preferences = try JSONDecoder().decode(SiteDisplayPreferences.self, from: data)
            } catch {
                Self.logger.error("site display settings unreadable: \(error.localizedDescription, privacy: .public)")
                preferences = SiteDisplayPreferences()
            }
        } else {
            preferences = SiteDisplayPreferences()
        }
    }

    func display(for url: URL) -> SiteDisplay {
        preferences.display(for: url)
    }

    /// The zoom of mobile pages on every site without one of its own.
    var defaultZoom: Double {
        get { preferences.defaultZoom }
        set { update { $0.setDefaultZoom(newValue) } }
    }

    /// The same for desktop pages.
    var defaultDesktopZoom: Double {
        get { preferences.defaultDesktopZoom }
        set { update { $0.setDefaultDesktopZoom(newValue) } }
    }

    func update(_ change: (inout SiteDisplayPreferences) -> Void) {
        var changed = preferences
        change(&changed)
        guard changed != preferences else { return }
        preferences = changed
        do {
            defaults.set(try JSONEncoder().encode(changed), forKey: Self.key)
        } catch {
            Self.logger.error("site display settings not saved: \(error.localizedDescription, privacy: .public)")
        }
    }
}
