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
        XCTAssertEqual(SiteDisplay.standard.largerZoom(widensDesktopPages: false), 1.15)
        XCTAssertEqual(SiteDisplay.standard.smallerZoom(widensDesktopPages: false), 0.85)
        XCTAssertNil(SiteDisplay(zoom: 3).largerZoom(widensDesktopPages: false))
        XCTAssertNil(SiteDisplay(zoom: 0.5).smallerZoom(widensDesktopPages: false))
        // A value between steps moves to the nearest step either way.
        XCTAssertEqual(SiteDisplay(zoom: 1.1).largerZoom(widensDesktopPages: false), 1.15)
        XCTAssertEqual(SiteDisplay(zoom: 1.1).smallerZoom(widensDesktopPages: false), 1)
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

    func testAStandardSiteKeepsThePagesViewport() {
        XCTAssertNil(SiteDisplay.standard.viewport(forViewWidth: 402, widensDesktopPages: true))
        XCTAssertNil(SiteDisplay(zoom: 1.5).viewport(forViewWidth: 0, widensDesktopPages: true))
    }

    func testZoomNarrowsTheWebViewsWidth() {
        XCTAssertEqual(SiteDisplay(zoom: 1.25).viewport(forViewWidth: 400, widensDesktopPages: false), Viewport(width: 320, scale: 1.25))
        XCTAssertEqual(SiteDisplay(zoom: 0.5).viewport(forViewWidth: 400, widensDesktopPages: false), Viewport(width: 800, scale: 0.5))
    }

    func testDesktopPagesStartAtTheDesktopWidth() {
        let desktop = SiteDisplay(prefersDesktop: true)
        XCTAssertEqual(desktop.viewport(forViewWidth: 512, widensDesktopPages: true), Viewport(width: 1024, scale: 0.5))
        // 100% is the desktop width, which the desktop zoom narrows as the
        // other zoom does the web view's.
        XCTAssertEqual(SiteDisplay(desktopZoom: 2, prefersDesktop: true).viewport(forViewWidth: 512, widensDesktopPages: true), Viewport(width: 512, scale: 1))
        // A web view already as wide keeps its own width.
        XCTAssertNil(desktop.viewport(forViewWidth: 1366, widensDesktopPages: true))
        XCTAssertEqual(SiteDisplay(desktopZoom: 1.25, prefersDesktop: true).viewport(forViewWidth: 1200, widensDesktopPages: true), Viewport(width: 960, scale: 1.25))
    }

    func testDesktopPagesKeepTheWebViewsWidthWhenNotWidened() {
        // A phone's screen: desktop pages change only what the site is told.
        XCTAssertNil(SiteDisplay(prefersDesktop: true).viewport(forViewWidth: 402, widensDesktopPages: false))
        XCTAssertEqual(SiteDisplay(zoom: 0.5, prefersDesktop: true).viewport(forViewWidth: 400, widensDesktopPages: false), Viewport(width: 800, scale: 0.5))
    }

    func testDesktopWidthKeepsItsOwnZoom() {
        var display = SiteDisplay(zoom: 1.25, prefersDesktop: true)
        // Laid out at the desktop width, the desktop zoom is in use.
        XCTAssertEqual(display.zoom(widensDesktopPages: true), 1)
        display.setZoom(0.75, widensDesktopPages: true)
        XCTAssertEqual(display, SiteDisplay(zoom: 1.25, desktopZoom: 0.75, prefersDesktop: true))
        XCTAssertEqual(display.largerZoom(widensDesktopPages: true), 0.85)
        // Not widened, desktop pages use the zoom mobile pages do.
        XCTAssertEqual(display.zoom(widensDesktopPages: false), 1.25)
        display.setZoom(1.5, widensDesktopPages: false)
        XCTAssertEqual(display, SiteDisplay(zoom: 1.5, desktopZoom: 0.75, prefersDesktop: true))
        // Back to mobile pages, the desktop zoom waits for their return.
        display.prefersDesktop = false
        XCTAssertEqual(display.zoom(widensDesktopPages: true), 1.5)
        XCTAssertEqual(display.viewport(forViewWidth: 600, widensDesktopPages: true), Viewport(width: 400, scale: 1.5))
    }

    func testSettingsSavedBeforeTheDesktopZoomRead() throws {
        let data = Data(#"{"sites":{"example.com":{"zoom":1.25,"prefersDesktop":true}}}"#.utf8)
        let preferences = try JSONDecoder().decode(SiteDisplayPreferences.self, from: data)
        XCTAssertEqual(preferences.display(for: article), SiteDisplay(zoom: 1.25, desktopZoom: 1, prefersDesktop: true))
    }
}
