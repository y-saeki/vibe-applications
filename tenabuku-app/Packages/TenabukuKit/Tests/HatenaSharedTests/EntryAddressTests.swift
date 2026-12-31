import Foundation
import HatenaShared
import XCTest

final class EntryAddressTests: XCTestCase {
    private func bookmarkable(_ string: String) -> String? {
        EntryAddress.bookmarkable(URL(string: string)!)?.absoluteString
    }

    private func entryPage(_ string: String) -> String? {
        EntryAddress.entryPage(for: URL(string: string)!)?.absoluteString
    }

    func testAPlaceInsideThePageIsLeftOut() {
        XCTAssertEqual(bookmarkable("https://example.com/a?b=c#section-2"), "https://example.com/a?b=c")
        XCTAssertEqual(bookmarkable("https://example.com/%E3%81%82?q=%26#x"), "https://example.com/%E3%81%82?q=%26")
    }

    func testAFragmentThatNamesThePageIsKept() {
        XCTAssertEqual(bookmarkable("https://example.com/#/posts/1"), "https://example.com/#/posts/1")
        XCTAssertEqual(bookmarkable("https://example.com/#!/posts/1"), "https://example.com/#!/posts/1")
    }

    func testOnlyWebPagesCanBeBookmarked() {
        XCTAssertNil(bookmarkable("about:blank"))
        XCTAssertNil(bookmarkable("blob:https://example.com/1"))
        XCTAssertNil(entryPage("about:blank"))
    }

    func testEntryPageTellsHTTPSFromHTTP() {
        XCTAssertEqual(entryPage("https://example.com/a?b=c&d=e"), "https://b.hatena.ne.jp/entry/s/example.com/a?b=c&d=e")
        XCTAssertEqual(entryPage("http://example.com/"), "https://b.hatena.ne.jp/entry/example.com/")
    }

    func testEntryPageKeepsTheFragmentAsPartOfTheAddress() {
        XCTAssertEqual(entryPage("https://example.com/#/posts/1"), "https://b.hatena.ne.jp/entry/s/example.com/%23/posts/1")
    }
}
