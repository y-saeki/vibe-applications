import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import HatenaShared

/// The signed-in user's own bookmarks, through the documented OAuth APIs:
/// https://developer.hatena.ne.jp/ja/documents/bookmark/apis/rest/
/// and the full-text search of one's own bookmarks:
/// https://developer.hatena.ne.jp/ja/documents/bookmark/apis/fulltext_search
public struct BookmarkAPI: Sendable {
    static let restBase = "https://bookmark.hatenaapis.com/rest/1"
    static let searchURL = "https://b.hatena.ne.jp/my/search/json"

    private let http: HatenaHTTPClient
    private let signer: OAuthSigner
    private let token: OAuthToken

    public init(http: HatenaHTTPClient, signer: OAuthSigner, token: OAuthToken) {
        self.http = http
        self.signer = signer
        self.token = token
    }

    /// The user's bookmark of `url`, or nil when there is none.
    public func bookmark(for url: URL) async throws -> MyBookmark? {
        let request = signed("GET", Self.url(Self.restBase + "/my/bookmark", [("url", url.absoluteString)]))
        let (data, response) = try await http.send(request)
        if response.statusCode == 404 {
            return nil
        }
        try HatenaHTTPClient.validate(response)
        return try JSONDecoder.hatena(MyBookmark.self, from: data, source: "official.my-bookmark")
    }

    /// Adds the bookmark, or replaces it when `url` is already bookmarked.
    @discardableResult
    public func save(_ draft: BookmarkDraft) async throws -> MyBookmark {
        var form: [(String, String)] = [("url", draft.url.absoluteString), ("comment", draft.comment)]
        form += draft.tags.map { ("tags", $0) }
        form.append(("private", draft.isPrivate ? "1" : "0"))
        let request = signed("POST", URL(string: Self.restBase + "/my/bookmark")!, form: form)
        let data = try await http.data(for: request)
        return try JSONDecoder.hatena(MyBookmark.self, from: data, source: "official.my-bookmark")
    }

    /// Deletes the bookmark. Deleting one that does not exist is not an error.
    public func delete(_ url: URL) async throws {
        let request = signed("DELETE", Self.url(Self.restBase + "/my/bookmark", [("url", url.absoluteString)]))
        let (_, response) = try await http.send(request)
        if response.statusCode == 404 {
            return
        }
        try HatenaHTTPClient.validate(response)
    }

    /// Every tag the user has used, with how many bookmarks carry it.
    public func tags() async throws -> [UserTag] {
        let data = try await http.data(for: signed("GET", URL(string: Self.restBase + "/my/tags")!))
        return try JSONDecoder.hatena(UserTagList.self, from: data, source: "official.my-tags").tags
    }

    public func me() async throws -> HatenaUser {
        let data = try await http.data(for: signed("GET", URL(string: Self.restBase + "/my")!))
        return try JSONDecoder.hatena(HatenaUser.self, from: data, source: "official.my")
    }

    /// Full-text search over the user's bookmarks (title, body, URL, comment).
    /// `limit` is at most 100, and no page reaches past `searchDepth`.
    public func search(_ query: String, offset: Int = 0, limit: Int = 20) async throws -> MyBookmarkSearchPage {
        let limit = min(limit, 100, max(Self.searchDepth - offset, 1))
        let url = Self.url(Self.searchURL, [("q", query), ("of", String(offset)), ("limit", String(limit))])
        let data = try await http.data(for: signed("GET", url))
        return try JSONDecoder.hatena(MyBookmarkSearchPage.self, from: data, source: "official.my-search")
    }

    /// How far into one search's hits the API reads, found by trying it: from
    /// this offset on it answers with no hits and a total of 0, however many
    /// matched. The documentation does not mention it.
    public static let searchDepth = 10_000

    private func signed(_ method: String, _ url: URL, form: [(String, String)] = []) -> URLRequest {
        signer.request(method: method, url: url, form: form, token: token)
    }

    static func url(_ base: String, _ query: [(String, String)]) -> URL {
        URL(string: base + "?" + PercentEncoding.encodeForm(query))!
    }
}

public struct BookmarkDraft: Equatable, Sendable {
    /// The most tags one bookmark can carry, which the API enforces.
    public static let maxTags = 10
    /// The longest comment, in `commentLength` units. Hatena cuts anything
    /// longer off at the end when it saves, without telling.
    public static let maxCommentLength = 100

    /// How long Hatena counts `comment`: each Unicode scalar up to U+00FF is a
    /// third of a character and every other scalar is one, rounded up. This is
    /// the `countBookmarkComment` the Hatena web editor uses, and the length
    /// its server cuts saved comments to. An emoji made of several scalars
    /// counts as several characters.
    public static func commentLength(_ comment: String) -> Int {
        (commentThirds(comment) + 2) / 3
    }

    /// `commentLength` before rounding, in thirds of a character.
    public static func commentThirds(_ comment: String) -> Int {
        comment.unicodeScalars.reduce(0) { $0 + ($1.value < 0x100 ? 1 : 3) }
    }

    /// A count of thirds as characters to one decimal place: 261 is "87.0",
    /// 260 is "86.7" and 1 is "0.3".
    public static func characters(thirds: Int) -> String {
        let decimal = ["0", "3", "7"][thirds % 3]
        return "\(thirds / 3).\(decimal)"
    }

    public var url: URL
    public var comment: String
    /// At most `maxTags`.
    public var tags: [String]
    public var isPrivate: Bool

    public init(url: URL, comment: String = "", tags: [String] = [], isPrivate: Bool = false) {
        self.url = url
        self.comment = comment
        self.tags = tags
        self.isPrivate = isPrivate
    }

    /// A draft that starts from the bookmark already saved for `url`.
    public init(url: URL, editing bookmark: MyBookmark) {
        self.init(url: url, comment: bookmark.comment, tags: bookmark.tags, isPrivate: bookmark.isPrivate)
    }

    /// How many more thirds of a character the comment can take; negative
    /// once it is too long. Counting in thirds, unlike `commentLength`, moves
    /// with every half-width character typed or deleted.
    public var commentRemainingThirds: Int {
        Self.maxCommentLength * 3 - Self.commentThirds(comment)
    }

    public var canAddTag: Bool {
        tags.count < Self.maxTags
    }

    /// Adds `tag` with surrounding spaces trimmed. Returns false, changing
    /// nothing, when it is empty, already there, or the draft is full.
    @discardableResult
    public mutating func addTag(_ tag: String) -> Bool {
        let tag = tag.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !tag.isEmpty, canAddTag, !tags.contains(tag) else { return false }
        tags.append(tag)
        return true
    }

    public mutating func removeTag(_ tag: String) {
        tags.removeAll { $0 == tag }
    }
}
