import Foundation

/// How the browser shows one site's pages, with the default zoom already
/// filled in for a site without one of its own.
public struct SiteDisplay: Equatable, Sendable {
    /// The zoom of the site's mobile pages, where 1 is the page as its site
    /// lays it out for the web view's width.
    public var zoom: Double
    /// The zoom of its desktop pages, on any screen. Where they are laid out
    /// at `desktopWidth`, 1 is that width. Kept apart from `zoom` because the
    /// same zoom gives a page twice as wide or more there.
    public var desktopZoom: Double
    /// Whether to ask the site for the pages it makes for desktop browsers.
    public var prefersDesktop: Bool

    public init(zoom: Double = 1, desktopZoom: Double = 1, prefersDesktop: Bool = false) {
        self.zoom = zoom
        self.desktopZoom = desktopZoom
        self.prefersDesktop = prefersDesktop
    }

    /// A site the reader has not changed, while the default zoom is 100%.
    public static let standard = SiteDisplay()

    /// The zooms there are to choose from: every `zoomStep` within
    /// `zoomRange`.
    public static let zoomRange: ClosedRange<Double> = 0.5...2
    public static let zoomStep = 0.05

    /// The nearest zoom there is to choose. Worked out from the whole number
    /// of steps, so that the same zoom is always the same `Double` however it
    /// was reached, and zooms can be compared with `==`.
    public static func nearestZoom(to zoom: Double) -> Double {
        let stepsToOne = 20.0
        let clamped = min(max(zoom, zoomRange.lowerBound), zoomRange.upperBound)
        return (clamped * stepsToOne).rounded() / stepsToOne
    }

    /// The next zoom up from `zoom`, or nil at the largest.
    public static func zoom(above zoom: Double) -> Double? {
        let next = nearestZoom(to: nearestZoom(to: zoom) + zoomStep)
        return next > zoom ? next : nil
    }

    /// The next zoom down from `zoom`, or nil at the smallest.
    public static func zoom(below zoom: Double) -> Double? {
        let next = nearestZoom(to: nearestZoom(to: zoom) - zoomStep)
        return next < zoom ? next : nil
    }

    /// The zoom in use: `desktopZoom` for desktop pages, `zoom` otherwise.
    public var currentZoom: Double {
        prefersDesktop ? desktopZoom : zoom
    }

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
    /// when `widensDesktopPages` and the web view is narrower; the zoom in
    /// use narrows it from there. The caller widens only on a screen of regular
    /// width: on a phone's, a page laid out for a desktop's shrinks to text
    /// too small to read.
    public func viewport(forViewWidth viewWidth: Double, widensDesktopPages: Bool) -> Viewport? {
        let zoom = currentZoom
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

/// The zooms pages start at, and how the browser shows each site the reader
/// has changed it for. Sites left as they were are not stored, so the list
/// only grows with the reader's own choices.
public struct SiteDisplayPreferences: Equatable, Sendable {
    /// What the reader chose for one site.
    struct Site: Codable, Equatable, Sendable {
        /// Nil for a site that follows the default zoom. A site set to 100%
        /// holds 1, which keeps it there when the default is something else.
        var zoom: Double?
        /// The same for its desktop pages, which have a default of their own.
        var desktopZoom: Double?
        var prefersDesktop = false

        private enum CodingKeys: String, CodingKey {
            case zoom, desktopZoom, prefersDesktop
        }
    }

    /// The zoom of mobile pages on every site without one of its own.
    public private(set) var defaultZoom = 1.0
    /// The zoom of desktop pages on every site without one of its own.
    public private(set) var defaultDesktopZoom = 1.0
    /// Keyed by `siteKey(for:)`.
    private(set) var sites: [String: Site] = [:]

    public init() {}

    /// The site a URL belongs to: its host, without a leading `www.`, so
    /// that `example.com` and `www.example.com` share their settings. Nil
    /// for a URL without a host.
    public static func siteKey(for url: URL) -> String? {
        guard let host = url.host?.lowercased(), !host.isEmpty else { return nil }
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }

    public func display(for url: URL) -> SiteDisplay {
        let site = site(for: url)
        return SiteDisplay(
            zoom: site.zoom ?? defaultZoom,
            desktopZoom: site.desktopZoom ?? defaultDesktopZoom,
            prefersDesktop: site.prefersDesktop
        )
    }

    /// Leaves the sites with a zoom of their own as they are, even one the
    /// new default happens to equal.
    public mutating func setDefaultZoom(_ zoom: Double) {
        defaultZoom = SiteDisplay.nearestZoom(to: zoom)
    }

    /// The same for desktop pages.
    public mutating func setDefaultDesktopZoom(_ zoom: Double) {
        defaultDesktopZoom = SiteDisplay.nearestZoom(to: zoom)
    }

    /// Changes the zoom in use on the site `url` belongs to, which is that of
    /// its desktop pages while it shows them, leaving the other one as it is.
    /// Choosing the default zoom goes back to following it. Like the changes
    /// below, does nothing for a URL without a host.
    public mutating func setZoom(_ zoom: Double, for url: URL) {
        let zoom = SiteDisplay.nearestZoom(to: zoom)
        let (defaultZoom, defaultDesktopZoom) = (defaultZoom, defaultDesktopZoom)
        update(for: url) { site in
            if site.prefersDesktop {
                site.desktopZoom = zoom == defaultDesktopZoom ? nil : zoom
            } else {
                site.zoom = zoom == defaultZoom ? nil : zoom
            }
        }
    }

    /// Whether the zoom in use is one the reader chose for the site.
    public func hasOwnZoom(for url: URL) -> Bool {
        let site = site(for: url)
        return (site.prefersDesktop ? site.desktopZoom : site.zoom) != nil
    }

    /// Forgets the site's own choice for the zoom in use, back to the default.
    public mutating func resetZoom(for url: URL) {
        update(for: url) { site in
            if site.prefersDesktop {
                site.desktopZoom = nil
            } else {
                site.zoom = nil
            }
        }
    }

    public mutating func togglePrefersDesktop(for url: URL) {
        update(for: url) { $0.prefersDesktop.toggle() }
    }

    private func site(for url: URL) -> Site {
        Self.siteKey(for: url).flatMap { sites[$0] } ?? Site()
    }

    private mutating func update(for url: URL, _ change: (inout Site) -> Void) {
        guard let key = Self.siteKey(for: url) else { return }
        var site = site(for: url)
        change(&site)
        sites[key] = site == Site() ? nil : site
    }
}

extension SiteDisplayPreferences: Codable {
    private enum CodingKeys: String, CodingKey {
        case defaultZoom, defaultDesktopZoom, sites
    }

    /// Settings saved before a default zoom existed wrote 1 for a site whose
    /// zoom the reader had not changed, so there it reads as following the
    /// default. Zooms since dropped, such as 300%, read as the nearest.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let savedDefault = try container.decodeIfPresent(Double.self, forKey: .defaultZoom)
        let savedDesktopDefault = try container.decodeIfPresent(Double.self, forKey: .defaultDesktopZoom)
        defaultZoom = SiteDisplay.nearestZoom(to: savedDefault ?? 1)
        defaultDesktopZoom = SiteDisplay.nearestZoom(to: savedDesktopDefault ?? 1)

        func ownZoom(_ zoom: Double?, hadDefault: Bool) -> Double? {
            guard let zoom = zoom.map(SiteDisplay.nearestZoom(to:)) else { return nil }
            return zoom == 1 && !hadDefault ? nil : zoom
        }
        sites = try container.decode([String: Site].self, forKey: .sites)
            .mapValues { site in
                Site(
                    zoom: ownZoom(site.zoom, hadDefault: savedDefault != nil),
                    desktopZoom: ownZoom(site.desktopZoom, hadDefault: savedDesktopDefault != nil),
                    prefersDesktop: site.prefersDesktop
                )
            }
            .filter { $0.value != Site() }
    }
}
