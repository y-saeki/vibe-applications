import Foundation

/// How the browser shows one site's pages.
public struct SiteDisplay: Codable, Equatable, Sendable {
    /// The page zoom, where 1 is the page as its site lays it out.
    public var zoom: Double
    /// Whether to ask the site for the pages it makes for desktop browsers.
    public var prefersDesktop: Bool

    public init(zoom: Double = 1, prefersDesktop: Bool = false) {
        self.zoom = zoom
        self.prefersDesktop = prefersDesktop
    }

    /// A site the reader has not changed.
    public static let standard = SiteDisplay()

    /// The steps the zoom moves through, as Safari's page zoom does.
    public static let zoomSteps: [Double] = [0.5, 0.75, 0.85, 1, 1.15, 1.25, 1.5, 1.75, 2, 2.5, 3]

    /// The next step up, or nil at the largest.
    public var largerZoom: Double? { Self.zoomSteps.first { $0 > zoom + 0.001 } }

    /// The next step down, or nil at the smallest.
    public var smallerZoom: Double? { Self.zoomSteps.last { $0 < zoom - 0.001 } }

    /// The width desktop pages are laid out for: that of a small laptop's
    /// window. On iPhone, asking for desktop pages changes only the user
    /// agent, so a site that follows the window's width would still lay out
    /// for the phone without it.
    public static let desktopWidth = 1024.0

    /// The viewport the page is given in a web view `viewWidth` points wide,
    /// or nil to leave the page's own. The page lays out for `width` and is
    /// scaled by `scale` to fill the web view.
    ///
    /// 100% is the web view's width, or `desktopWidth` for desktop pages
    /// when `widensDesktopPages` and the web view is narrower; the zoom
    /// narrows it from there. The caller widens only on a screen of regular
    /// width: on a phone's, a page laid out for a desktop's shrinks to text
    /// too small to read.
    public func viewport(forViewWidth viewWidth: Double, widensDesktopPages: Bool) -> Viewport? {
        guard viewWidth > 0, zoom > 0 else { return nil }
        let base = prefersDesktop && widensDesktopPages ? max(Self.desktopWidth, viewWidth) : viewWidth
        guard base != viewWidth || abs(zoom - 1) > 0.001 else { return nil }
        let width = max(1, (base / zoom).rounded())
        return Viewport(width: Int(width), scale: viewWidth / width)
    }
}

/// A viewport the browser gives a page in place of the page's own.
public struct Viewport: Equatable, Sendable {
    /// The width, in CSS pixels, the page lays out for.
    public var width: Int
    /// The page's initial scale, which makes `width` fill the web view.
    public var scale: Double

    public init(width: Int, scale: Double) {
        self.width = width
        self.scale = scale
    }
}

/// How the browser shows each site the reader has changed it for. Sites left
/// as they were are not stored, so the list only grows with the reader's own
/// choices.
public struct SiteDisplayPreferences: Codable, Equatable, Sendable {
    /// Keyed by `siteKey(for:)`.
    public private(set) var sites: [String: SiteDisplay]

    public init(sites: [String: SiteDisplay] = [:]) {
        self.sites = sites.filter { $0.value != .standard }
    }

    /// The site a URL belongs to: its host, without a leading `www.`, so
    /// that `example.com` and `www.example.com` share their settings. Nil
    /// for a URL without a host.
    public static func siteKey(for url: URL) -> String? {
        guard let host = url.host?.lowercased(), !host.isEmpty else { return nil }
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }

    public func display(for url: URL) -> SiteDisplay {
        Self.siteKey(for: url).flatMap { sites[$0] } ?? .standard
    }

    /// Changes the settings for the site `url` belongs to. Does nothing for a
    /// URL without a host.
    public mutating func update(for url: URL, _ change: (inout SiteDisplay) -> Void) {
        guard let key = Self.siteKey(for: url) else { return }
        var display = sites[key] ?? .standard
        change(&display)
        sites[key] = display == .standard ? nil : display
    }
}
