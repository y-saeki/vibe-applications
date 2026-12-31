import Foundation
import PageDisplay
import XCTest

final class SiteDisplayPreferencesTests: XCTestCase {
    private let article = URL(string: "https://www.Example.com/blog/1")!
    private let other = URL(string: "https://example.org/")!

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
        preferences.setZoom(1.25, for: article)
        XCTAssertEqual(preferences.display(for: URL(string: "http://example.com/other")!).zoom, 1.25)
        XCTAssertEqual(preferences.display(for: URL(string: "https://example.org/")!), .standard)
        XCTAssertEqual(preferences.display(for: URL(string: "https://blog.example.com/")!), .standard)
    }

    func testZoomAndDesktopAreKeptTogether() {
        var preferences = SiteDisplayPreferences()
        preferences.setZoom(0.85, for: article)
        preferences.togglePrefersDesktop(for: article)
        XCTAssertEqual(preferences.display(for: article), SiteDisplay(zoom: 0.85, prefersDesktop: true))
    }

    func testASiteBackToTheDefaultsIsForgotten() {
        var preferences = SiteDisplayPreferences()
        preferences.setZoom(1.5, for: article)
        preferences.togglePrefersDesktop(for: article)
        preferences.setZoom(0.75, for: article)
        preferences.resetZoom(for: article)
        preferences.togglePrefersDesktop(for: article)
        preferences.resetZoom(for: article)
        XCTAssertEqual(preferences, SiteDisplayPreferences())
    }

    func testAURLWithoutAHostChangesNothing() {
        var preferences = SiteDisplayPreferences()
        preferences.setZoom(2, for: URL(string: "about:blank")!)
        XCTAssertEqual(preferences, SiteDisplayPreferences())
    }

    func testTheDefaultZoomIsForSitesWithoutTheirOwn() {
        var preferences = SiteDisplayPreferences()
        preferences.setZoom(1.5, for: article)
        preferences.togglePrefersDesktop(for: other)
        preferences.setDefaultZoom(1.2)
        XCTAssertEqual(preferences.display(for: article).zoom, 1.5)
        XCTAssertTrue(preferences.hasOwnZoom(for: article))
        // A site changed in another way still follows the default zoom.
        XCTAssertEqual(preferences.display(for: other), SiteDisplay(zoom: 1.2, prefersDesktop: true))
        XCTAssertFalse(preferences.hasOwnZoom(for: other))

        preferences.resetZoom(for: article)
        XCTAssertEqual(preferences.display(for: article).zoom, 1.2)
        XCTAssertFalse(preferences.hasOwnZoom(for: article))
    }

    func testASiteCanBeKeptAt100PercentUnderAnotherDefault() throws {
        var preferences = SiteDisplayPreferences()
        preferences.setDefaultZoom(1.2)
        preferences.setZoom(1, for: article)
        XCTAssertEqual(preferences.display(for: article).zoom, 1)
        // Also once saved, and once the default has passed over 100%.
        let data = try JSONEncoder().encode(preferences)
        var restored = try JSONDecoder().decode(SiteDisplayPreferences.self, from: data)
        restored.setDefaultZoom(1)
        XCTAssertTrue(restored.hasOwnZoom(for: article))
        restored.setDefaultZoom(0.8)
        XCTAssertEqual(restored.display(for: article).zoom, 1)
    }

    func testChoosingTheDefaultZoomFollowsItAgain() {
        var preferences = SiteDisplayPreferences()
        preferences.setDefaultZoom(1.2)
        preferences.setZoom(1.25, for: article)
        preferences.setZoom(1.2, for: article)
        preferences.setDefaultZoom(1.4)
        XCTAssertEqual(preferences.display(for: article).zoom, 1.4)
    }

    func testDesktopPagesHaveADefaultZoomOfTheirOwn() {
        var preferences = SiteDisplayPreferences()
        preferences.setDefaultZoom(1.2)
        preferences.togglePrefersDesktop(for: article)
        XCTAssertEqual(preferences.display(for: article).currentZoom, 1)
        preferences.setDefaultDesktopZoom(1.4)
        XCTAssertEqual(preferences.display(for: article).currentZoom, 1.4)
        XCTAssertEqual(preferences.display(for: other).currentZoom, 1.2)
        XCTAssertFalse(preferences.hasOwnZoom(for: article))

        // The site's own wins, and only for its desktop pages.
        preferences.setZoom(1, for: article)
        XCTAssertTrue(preferences.hasOwnZoom(for: article))
        XCTAssertEqual(preferences.display(for: article), SiteDisplay(zoom: 1.2, desktopZoom: 1, prefersDesktop: true))
        preferences.setZoom(1.4, for: article)
        XCTAssertFalse(preferences.hasOwnZoom(for: article))
        preferences.setZoom(1.5, for: article)
        preferences.resetZoom(for: article)
        XCTAssertEqual(preferences.display(for: article).currentZoom, 1.4)
    }

    func testZoomMovesInStepsOfFivePercent() {
        var zooms = [0.5]
        while let next = SiteDisplay.zoom(above: zooms.last!) { zooms.append(next) }
        XCTAssertEqual(zooms, stride(from: 50, through: 200, by: 5).map { Double($0) / 100 })

        var back = [2.0]
        while let next = SiteDisplay.zoom(below: back.last!) { back.append(next) }
        XCTAssertEqual(back, zooms.reversed())
    }

    func testZoomIsHeldToTheStepsAndTheRange() {
        XCTAssertEqual(SiteDisplay.nearestZoom(to: 1.16), 1.15)
        XCTAssertEqual(SiteDisplay.nearestZoom(to: 0.1), 0.5)
        XCTAssertEqual(SiteDisplay.nearestZoom(to: 3), 2)

        var preferences = SiteDisplayPreferences()
        preferences.setDefaultZoom(1.234)
        XCTAssertEqual(preferences.defaultZoom, 1.25)
        preferences.setZoom(9, for: article)
        XCTAssertEqual(preferences.display(for: article).zoom, 2)
    }

    func testRoundTrip() throws {
        var preferences = SiteDisplayPreferences()
        preferences.setDefaultZoom(1.1)
        preferences.setDefaultDesktopZoom(0.9)
        preferences.setZoom(1.75, for: article)
        preferences.togglePrefersDesktop(for: other)
        let data = try JSONEncoder().encode(preferences)
        XCTAssertEqual(try JSONDecoder().decode(SiteDisplayPreferences.self, from: data), preferences)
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
        XCTAssertEqual(SiteDisplay(desktopZoom: 0.5, prefersDesktop: true).viewport(forViewWidth: 400, widensDesktopPages: false), Viewport(width: 800, scale: 0.5))
    }

    func testDesktopPagesKeepTheirOwnZoom() {
        var preferences = SiteDisplayPreferences()
        preferences.setZoom(1.25, for: article)
        preferences.togglePrefersDesktop(for: article)
        XCTAssertEqual(preferences.display(for: article).currentZoom, 1)
        preferences.setZoom(0.75, for: article)
        let desktop = preferences.display(for: article)
        XCTAssertEqual(desktop, SiteDisplay(zoom: 1.25, desktopZoom: 0.75, prefersDesktop: true))
        // The same zoom on either screen, though only one widens the page.
        XCTAssertEqual(desktop.viewport(forViewWidth: 600, widensDesktopPages: false), Viewport(width: 800, scale: 0.75))
        XCTAssertEqual(desktop.viewport(forViewWidth: 600, widensDesktopPages: true)?.width, 1365)
        // Back to mobile pages, the desktop zoom waits for their return.
        preferences.togglePrefersDesktop(for: article)
        let mobile = preferences.display(for: article)
        XCTAssertEqual(mobile.currentZoom, 1.25)
        XCTAssertEqual(mobile.viewport(forViewWidth: 600, widensDesktopPages: true), Viewport(width: 480, scale: 1.25))
    }

    func testSettingsSavedBeforeTheDefaultZoomRead() throws {
        let data = Data(#"""
        {"sites":{
            "example.com":{"zoom":1.25,"prefersDesktop":true},
            "example.org":{"zoom":1,"desktopZoom":0.75,"prefersDesktop":true},
            "example.net":{"zoom":3,"desktopZoom":1,"prefersDesktop":false}
        }}
        """#.utf8)
        var preferences = try JSONDecoder().decode(SiteDisplayPreferences.self, from: data)
        XCTAssertEqual(preferences.defaultZoom, 1)
        preferences.setDefaultZoom(1.2)
        XCTAssertEqual(preferences.display(for: article), SiteDisplay(zoom: 1.25, desktopZoom: 1, prefersDesktop: true))
        // 1 was written for a zoom never changed, so it follows the default.
        XCTAssertEqual(preferences.display(for: other), SiteDisplay(zoom: 1.2, desktopZoom: 0.75, prefersDesktop: true))
        XCTAssertEqual(preferences.display(for: URL(string: "https://example.net/")!).zoom, 2)
    }
    func testSettingsSavedBeforeTheDesktopDefaultZoomRead() throws {
        let data = Data(#"""
        {"defaultZoom":1.2,"sites":{
            "example.com":{"zoom":1,"desktopZoom":1,"prefersDesktop":true},
            "example.org":{"desktopZoom":0.75,"prefersDesktop":true}
        }}
        """#.utf8)
        var preferences = try JSONDecoder().decode(SiteDisplayPreferences.self, from: data)
        preferences.setDefaultDesktopZoom(1.1)
        // The desktop zoom's 1 was one never changed; the other's was chosen.
        XCTAssertEqual(preferences.display(for: article), SiteDisplay(zoom: 1, desktopZoom: 1.1, prefersDesktop: true))
        XCTAssertEqual(preferences.display(for: other), SiteDisplay(zoom: 1.2, desktopZoom: 0.75, prefersDesktop: true))
    }
}
