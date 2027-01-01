import Foundation

/// What the browser does with a URL a page moves to, which may belong to
/// another app rather than to the web view.
public enum AppHandoff: Equatable, Sendable {
    /// The web view loads it.
    case load
    /// It goes to the system, which opens the app it belongs to.
    case open
    /// Nothing happens, and the page stays as it is.
    case ignore

    /// How long after a tap a page may still open another app. YouTube's
    /// "open app" button moves to the App Store about four seconds after the
    /// tap, when the app did not open.
    public static let tapWindow: TimeInterval = 10

    /// Schemes that stay inside the web view.
    private static let webSchemes: Set<String> = ["http", "https", "about", "data", "blob", "javascript", "file"]

    /// - Parameters:
    ///   - isLink: Whether the reader followed a link. A page that handles the
    ///     tap in its own script, as YouTube does, moves without one.
    ///   - isMainFrame: Whether the whole page moves, or a new window opens,
    ///     rather than a frame inside the page.
    ///   - sinceTap: The time since the reader last tapped the page, or nil
    ///     when they have not, or when that tap already opened an app.
    public static func decide(
        for url: URL,
        isLink: Bool,
        isMainFrame: Bool,
        sinceTap: TimeInterval?
    ) -> AppHandoff {
        guard let scheme = url.scheme?.lowercased(), !webSchemes.contains(scheme) else { return .load }
        if isLink { return .open }
        guard isMainFrame else { return .load }
        // A page must not send the reader to another app by itself.
        guard let sinceTap, sinceTap <= tapWindow else { return .ignore }
        return .open
    }
}
