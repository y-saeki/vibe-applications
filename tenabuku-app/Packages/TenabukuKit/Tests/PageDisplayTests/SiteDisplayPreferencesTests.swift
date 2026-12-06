import Foundation
import PageDisplay
import XCTest

final class SiteDisplayPreferencesTests: XCTestCase {
    private let article = URL(string: "https://www.Example.com/blog/1")!

    func testSiteKeyIsTheHostWithoutWWW() {
        XCTAssertEqual(SiteDisplayPreferences.siteKey(for: article), "example.com")
        XCTAssertEqual(SiteDisplayPreferences.siteKey(for: URL(string: "https://blog.example.com/")!), "blog.example.com")
        XCTAssertNil(SiteDisplayPreferences.siteKey(for: URL(string: "about:blank")!))
    }

    func testAnUnchangedSiteIsStandard() {
        XCTAssertEqual(SiteDisplayPreferences().display(for: article), .standard)
    }

    func testSettingsAreSharedAcrossTheSiteOnly() {
        var preferences = SiteDisplayPreferences()
        preferences.update(for: article) { $0.zoom = 1.25 }
        XCTAssertEqual(preferences.display(for: URL(string: "http://example.com/other")!).zoom, 1.25)
        XCTAssertEqual(preferences.display(for: URL(string: "https://example.org/")!), .standard)
        XCTAssertEqual(preferences.display(for: URL(string: "https://blog.example.com/")!), .standard)
    }

    func testZoomAndDesktopAreKeptTogether() {
        var preferences = SiteDisplayPreferences()
        preferences.update(for: article) { $0.prefersDesktop = true }
        preferences.update(for: article) { $0.zoom = 0.85 }
        XCTAssertEqual(preferences.display(for: article), SiteDisplay(zoom: 0.85, prefersDesktop: true))
    }

    func testASiteBackToStandardIsForgotten() {
        var preferences = SiteDisplayPreferences()
        preferences.update(for: article) { $0.zoom = 1.5 }
        preferences.update(for: article) { $0.zoom = 1 }
        XCTAssertEqual(preferences, SiteDisplayPreferences())
        XCTAssertTrue(preferences.sites.isEmpty)
    }

    func testAURLWithoutAHostChangesNothing() {
        var preferences = SiteDisplayPreferences()
        preferences.update(for: URL(string: "about:blank")!) { $0.zoom = 2 }
        XCTAssertTrue(preferences.sites.isEmpty)
    }

    func testZoomStepsStopAtTheEnds() {
        XCTAssertEqual(SiteDisplay.standard.largerZoom, 1.15)
        XCTAssertEqual(SiteDisplay.standard.smallerZoom, 0.85)
        XCTAssertNil(SiteDisplay(zoom: 3).largerZoom)
        XCTAssertNil(SiteDisplay(zoom: 0.5).smallerZoom)
        // A value between steps moves to the nearest step either way.
        XCTAssertEqual(SiteDisplay(zoom: 1.1).largerZoom, 1.15)
        XCTAssertEqual(SiteDisplay(zoom: 1.1).smallerZoom, 1)
    }

    func testRoundTripDropsStandardSites() throws {
        var preferences = SiteDisplayPreferences()
        preferences.update(for: article) { $0.zoom = 1.75 }
        preferences.update(for: URL(string: "https://example.org/")!) { $0.prefersDesktop = true }
        let data = try JSONEncoder().encode(preferences)
        XCTAssertEqual(try JSONDecoder().decode(SiteDisplayPreferences.self, from: data), preferences)

        let withStandard = SiteDisplayPreferences(sites: ["example.net": .standard, "example.com": SiteDisplay(zoom: 2)])
        XCTAssertEqual(withStandard.sites.keys.sorted(), ["example.com"])
    }
}
