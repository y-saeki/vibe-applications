import Foundation
import PageNavigation
import XCTest

final class AppHandoffTests: XCTestCase {
    private let youTube = URL(string: "vnd.youtube://m.youtube.com/watch?v=abc")!

    private func decide(
        _ url: URL, isLink: Bool = false, isMainFrame: Bool = true, sinceTap: TimeInterval? = nil,
        appWasMissing: Bool = false
    ) -> AppHandoff {
        AppHandoff.decide(
            for: url, isLink: isLink, isMainFrame: isMainFrame, sinceTap: sinceTap, appWasMissing: appWasMissing
        )
    }

    func testWebPagesStayInTheBrowser() {
        for address in ["https://example.com/", "HTTP://example.com/", "about:blank", "blob:https://example.com/1"] {
            XCTAssertEqual(decide(URL(string: address)!, isLink: true, sinceTap: 0), .load, address)
            XCTAssertEqual(decide(URL(string: address)!), .load, address)
        }
    }

    func testALinkToAnAppOpensIt() {
        XCTAssertEqual(decide(URL(string: "mailto:a@example.com")!, isLink: true), .open)
        XCTAssertEqual(decide(youTube, isLink: true, isMainFrame: false), .open)
    }

    func testAScriptOpensAnAppAfterATap() {
        XCTAssertEqual(decide(youTube, sinceTap: 0.01), .open)
        XCTAssertEqual(decide(youTube, sinceTap: AppHandoff.tapWindow + 0.1), .ignore)
    }

    func testTheAppStoreOpensLaterOnlyForAMissingApp() {
        let store = URL(string: "itms-appss://apps.apple.com/app/apple-store/id544007664")!
        XCTAssertEqual(decide(store, sinceTap: 4, appWasMissing: true), .open)
        XCTAssertEqual(decide(store, sinceTap: AppHandoff.storeWindow + 0.1, appWasMissing: true), .ignore)
        XCTAssertEqual(decide(store, sinceTap: 4), .ignore)
        XCTAssertEqual(decide(youTube, sinceTap: 4, appWasMissing: true), .ignore)
    }

    func testAPageCannotOpenAnAppByItself() {
        XCTAssertEqual(decide(youTube), .ignore)
    }

    func testAFrameInsideThePageIsLeftToTheWebView() {
        XCTAssertEqual(decide(youTube, isMainFrame: false, sinceTap: 0), .load)
    }
}
