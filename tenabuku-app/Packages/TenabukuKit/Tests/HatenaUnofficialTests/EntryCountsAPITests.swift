import Foundation
@testable import HatenaUnofficial
import HatenaShared
import HatenaTestSupport
import XCTest

final class EntryCountsAPITests: XCTestCase {
    private let page = URL(string: "https://example.com/a?b=c")!

    func testReadsTheCountsOfThePage() async throws {
        let transport = StubTransport(body: #"{"title":"例","total_bookmarks":117,"total_comments":31}"#)

        let counts = try await EntryCountsAPI(http: .stub(transport)).counts(for: page)

        XCTAssertEqual(counts, EntryCounts(bookmarks: 117, comments: 31))
        XCTAssertEqual(
            transport.requests.first?.url?.absoluteString,
            "https://b.hatena.ne.jp/api/entry/info?url=https%3A%2F%2Fexample.com%2Fa%3Fb%3Dc"
        )
    }

    func testAnUnbookmarkedPageCountsNothing() async throws {
        let api = EntryCountsAPI(http: .stub(StubTransport(status: 404, body: "404 Not Found")))

        let counts = try await api.counts(for: page)

        XCTAssertEqual(counts, .none)
    }

    func testAChangedShapeIsReportedAsABreakage() async throws {
        let api = EntryCountsAPI(http: .stub(StubTransport(body: #"{"title":"例"}"#)))

        do {
            _ = try await api.counts(for: page)
            XCTFail("should throw")
        } catch HatenaError.parseFailed(let source, _) {
            XCTAssertEqual(source, EntryCountsAPI.source)
        }
    }
}
