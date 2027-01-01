import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import HatenaShared

/// How many bookmarks a page has, and how many of them carry a comment.
public struct EntryCounts: Equatable, Sendable {
    public let bookmarks: Int
    public let comments: Int

    public init(bookmarks: Int, comments: Int) {
        self.bookmarks = bookmarks
        self.comments = comments
    }

    public static let none = EntryCounts(bookmarks: 0, comments: 0)
}

/// The counts of a page known only by its URL. The documented count API has
/// the bookmarks but not the comments, so this reads the same JSON as
/// `EntryImageAPI`, which needs no sign-in.
public struct EntryCountsAPI: Sendable {
    static let source = "unofficial.entry-info-counts"

    private let http: HatenaHTTPClient

    public init(http: HatenaHTTPClient) {
        self.http = http
    }

    public func counts(for url: URL) async throws -> EntryCounts {
        let (data, response) = try await http.send(URLRequest(url: EntryImageAPI.url(for: url)))
        // An unbookmarked URL is answered with 404.
        if response.statusCode == 404 {
            return .none
        }
        try HatenaHTTPClient.validate(response)
        let info = try JSONDecoder.hatena(Info.self, from: data, source: Self.source)
        return EntryCounts(bookmarks: info.bookmarks.value, comments: info.comments.value)
    }

    private struct Info: Decodable {
        let bookmarks: LooseInt
        let comments: LooseInt

        enum CodingKeys: String, CodingKey {
            case bookmarks = "total_bookmarks"
            case comments = "total_comments"
        }
    }
}
