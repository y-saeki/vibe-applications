import Foundation

/// How Hatena Bookmark addresses a web page.
public enum EntryAddress {
    /// The URL to look up or bookmark for the page a browser shows, or nil
    /// for what cannot be bookmarked, such as `about:blank`.
    ///
    /// Hatena keeps an entry apart for each fragment, so a page reached
    /// through its table of contents would seem to have no comments. The
    /// fragment goes, unless the site routes its pages by it (`#/`, `#!`).
    public static func bookmarkable(_ page: URL) -> URL? {
        guard isWebPage(page), var components = URLComponents(url: page, resolvingAgainstBaseURL: true) else {
            return nil
        }
        if let fragment = components.percentEncodedFragment, !fragment.hasPrefix("/"), !fragment.hasPrefix("!") {
            components.percentEncodedFragment = nil
        }
        return components.url
    }

    /// The page listing everyone's comments on `url`. In the form the website
    /// links to, `/entry/s/example.com/`, which Hatena's own app opens as a
    /// universal link; `/entry?url=` only redirects there.
    public static func entryPage(for url: URL) -> URL? {
        guard isWebPage(url) else { return nil }
        let address = url.absoluteString
        guard let separator = address.range(of: "://") else { return nil }
        let secure = url.scheme?.lowercased() == "https" ? "s/" : ""
        let rest = address[separator.upperBound...].replacingOccurrences(of: "#", with: "%23")
        return URL(string: "https://b.hatena.ne.jp/entry/" + secure + rest)
    }

    private static func isWebPage(_ url: URL) -> Bool {
        ["http", "https"].contains(url.scheme?.lowercased()) && url.host() != nil
    }
}
