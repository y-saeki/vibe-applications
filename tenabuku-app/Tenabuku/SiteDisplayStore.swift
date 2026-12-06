import Foundation
import Observation
import PageDisplay
import os

/// How the browser shows each site: its zoom, and whether to ask for the
/// pages made for desktop browsers. Kept in UserDefaults, like the shelf
/// settings.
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

    func update(for url: URL, _ change: (inout SiteDisplay) -> Void) {
        var changed = preferences
        changed.update(for: url, change)
        guard changed != preferences else { return }
        preferences = changed
        do {
            defaults.set(try JSONEncoder().encode(changed), forKey: Self.key)
        } catch {
            Self.logger.error("site display settings not saved: \(error.localizedDescription, privacy: .public)")
        }
    }
}
