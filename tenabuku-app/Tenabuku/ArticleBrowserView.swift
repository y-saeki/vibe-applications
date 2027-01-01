import HatenaFeed
import HatenaShared
import HatenaUnofficial
import PageDisplay
import PageNavigation
import SwiftUI
import UIKit
import WebKit

/// Owns the web view, so that its page survives the view being rebuilt when the
/// available space changes, as it does when iPhone Duo opens or closes.
@MainActor
@Observable
final class ArticleBrowserModel: NSObject {
    let entry: FeedItem
    private(set) var pageURL: URL?
    private(set) var pageTitle: String?
    /// The counts of the pages shown so far, by the URL they are bookmarked
    /// under, so that going back does not ask Hatena again.
    private(set) var counts: [URL: EntryCounts] = [:]
    private(set) var canGoBack = false
    private(set) var canGoForward = false
    private(set) var isLoading = false
    private(set) var progress = 0.0
    private(set) var loadError: Error?
    /// Whether the reader last scrolled down the page, which hides the bar
    /// along the bottom. Scrolling up, or reaching the top of the page,
    /// brings it back.
    private(set) var isScrollingDown = false
    /// Whether the page has taken the whole screen with its own full-screen
    /// button, such as a web comic viewer's.
    private(set) var isPageFullScreen = false
    /// Whether the load in progress was stopped because it led to another app.
    @ObservationIgnored private var leftLoadToApp = false
    @ObservationIgnored private var lastOffset: CGFloat = 0
    @ObservationIgnored private var travel: CGFloat = 0
    /// How far a finger moves the page one way before the bar follows, so
    /// that a page nudged back and forth while reading leaves it alone.
    private static let scrollThreshold: CGFloat = 24

    @ObservationIgnored private(set) lazy var webView = makeWebView()
    @ObservationIgnored private var observations: [NSKeyValueObservation] = []

    init(entry: FeedItem) {
        self.entry = entry
        self.pageURL = entry.link
    }

    func goBack() { webView.goBack() }
    func goForward() { webView.goForward() }

    func reload() {
        loadError = nil
        if webView.url == nil {
            webView.load(URLRequest(url: entry.link))
        } else {
            webView.reload()
        }
    }

    /// The page shown, which following a link inside the article makes another
    /// than `entry`, as something to read the comments of or to bookmark. Nil
    /// when it is not a web page.
    var pageItem: FeedItem? {
        guard let url = EntryAddress.bookmarkable(pageURL ?? entry.link) else { return nil }
        let title = pageTitle.flatMap { $0.isEmpty ? nil : $0 }
        return FeedItem(title: title ?? url.host() ?? url.absoluteString, link: url)
    }

    /// Reads the counts of `url` once the page has stayed for a moment, so that
    /// redirects and pages passed through are not asked about. A failure only
    /// leaves the counts out.
    func loadCounts(of url: URL?) async {
        guard let url, counts[url] == nil else { return }
        do {
            try await Task.sleep(for: .seconds(1))
            counts[url] = try await AppServices.entryCounts.counts(for: url)
        } catch is CancellationError {
            // Moved on to another page, or left the browser.
        } catch {
            FailureLog.record(error)
        }
    }

    /// Shows the page in Safari's Reader, over the browser.
    func showReader() {
        guard let url = pageURL, EntryAddress.bookmarkable(url) != nil else { return }
        ReaderPresenter.present(url, over: webView)
    }

    /// How the site of the page shown is set to look.
    var siteDisplay: SiteDisplay {
        SiteDisplayStore.shared.display(for: siteURL)
    }

    /// The zoom in use: the one for the site's desktop pages while it shows
    /// them, or the other one.
    var zoom: Double { siteDisplay.currentZoom }
    /// Whether that zoom is the site's own rather than the default.
    var hasOwnZoom: Bool {
        SiteDisplayStore.shared.preferences.hasOwnZoom(for: siteURL)
    }

    /// The page whose site the display settings are for.
    var siteURL: URL { pageURL ?? entry.link }

    func setZoom(_ zoom: Double) {
        SiteDisplayStore.shared.update { $0.setZoom(zoom, for: siteURL) }
        (webView as? ArticleWebView)?.applySiteZoom(for: siteURL)
    }

    func resetZoom() {
        SiteDisplayStore.shared.update { $0.resetZoom(for: siteURL) }
        (webView as? ArticleWebView)?.applySiteZoom(for: siteURL)
    }

    /// Asks the site for its desktop pages, or back for its mobile ones, and
    /// loads the page again to get them: the choice only reaches a site as
    /// a page is requested.
    func togglePrefersDesktop() {
        SiteDisplayStore.shared.update { $0.togglePrefersDesktop(for: siteURL) }
        reload()
    }

    func extendsToBottomEdge(_ extends: Bool) {
        (webView as? ArticleWebView)?.extendsToBottomEdge = extends
    }

    private func makeWebView() -> WKWebView {
        // A page the list started when the finger rested on its row, or that
        // a long press previewed, carries on from where it got to.
        let preloaded = PagePreloader.shared.take(entry.link)
        let webView = preloaded ?? ArticleWebView()
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = true
        webView.onPageFullScreenChange = { [weak self] in self?.isPageFullScreen = $0 }
        observations = [
            webView.scrollView.observe(\.contentOffset, options: [.new]) { [weak self] scrollView, _ in
                MainActor.assumeIsolated { self?.didScroll(scrollView) }
            },
            observe(webView, \.url) { model, webView in
                model.pageURL = webView.url ?? model.pageURL
                // Each site keeps its own zoom, so following a link to
                // another site changes it.
                (webView as? ArticleWebView)?.applySiteZoom(for: webView.url)
            },
            observe(webView, \.title) { model, webView in model.pageTitle = webView.title },
            observe(webView, \.canGoBack) { model, webView in model.canGoBack = webView.canGoBack },
            observe(webView, \.canGoForward) { model, webView in model.canGoForward = webView.canGoForward },
            observe(webView, \.isLoading) { model, webView in model.isLoading = webView.isLoading },
            observe(webView, \.estimatedProgress) { model, webView in model.progress = webView.estimatedProgress },
        ]
        if preloaded == nil {
            webView.load(URLRequest(url: entry.link))
        }
        return webView
    }

    private func didScroll(_ scrollView: UIScrollView) {
        let offset = scrollView.contentOffset.y
        defer { lastOffset = offset }
        if offset <= -scrollView.adjustedContentInset.top {
            travel = 0
            isScrollingDown = false
            return
        }
        // Only the reader's own scrolling: a page that moves itself, or the
        // insets changing as the bar comes and goes, leaves the bar as it is.
        guard scrollView.isDragging || scrollView.isDecelerating else { return }
        let delta = offset - lastOffset
        // At the foot of the page the bounce pulls it back up.
        let bottom = scrollView.contentSize.height - scrollView.bounds.height + scrollView.adjustedContentInset.bottom
        guard offset < bottom else { return }
        travel = (travel >= 0) == (delta >= 0) ? travel + delta : delta
        if travel > Self.scrollThreshold {
            isScrollingDown = true
        } else if travel < -Self.scrollThreshold {
            isScrollingDown = false
        }
    }

    // WKWebView documents these key paths as observable and reports them on the main thread.
    private func observe<Value>(
        _ webView: WKWebView,
        _ keyPath: KeyPath<WKWebView, Value>,
        update: @escaping @MainActor (ArticleBrowserModel, WKWebView) -> Void
    ) -> NSKeyValueObservation {
        webView.observe(keyPath, options: [.initial]) { [weak self] webView, _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                update(self, webView)
            }
        }
    }
}

extension ArticleBrowserModel: WKNavigationDelegate {
    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction,
        preferences: WKWebpagePreferences,
        decisionHandler: @escaping @MainActor (WKNavigationActionPolicy, WKWebpagePreferences) -> Void
    ) {
        let articleWebView = webView as? ArticleWebView
        if let url = navigationAction.request.url {
            let handoff = AppHandoff.decide(
                for: url,
                isLink: navigationAction.navigationType == .linkActivated,
                isMainFrame: navigationAction.targetFrame?.isMainFrame ?? true,
                sinceTap: articleWebView?.timeSinceTap,
                appWasMissing: articleWebView?.appWasMissing ?? false
            )
            if handoff != .load {
                if handoff == .open {
                    UIApplication.shared.open(url) { [weak articleWebView] opened in
                        // One tap opens one app: back from it, the page may
                        // still go on to the App Store, as YouTube's does when
                        // it takes the app for missing.
                        if opened {
                            articleWebView?.forgetTap()
                        } else {
                            articleWebView?.appWasMissing = true
                        }
                    }
                }
                leftLoadToApp = true
                decisionHandler(.cancel, preferences)
                return
            }
        }
        articleWebView?.prepare(for: navigationAction, preferences: preferences)
        decisionHandler(.allow, preferences)
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        loadError = nil
        leftLoadToApp = false
        // A new page starts with the bar in view, and out of the last one's
        // full screen.
        isScrollingDown = false
        (webView as? ArticleWebView)?.resetPageFullScreen()
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        (webView as? ArticleWebView)?.resetPageFullScreen()
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        record(error)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        record(error)
    }

    private func record(_ error: Error) {
        // Following another link cancels the load in progress, which is not a failure.
        guard (error as? URLError)?.code != .cancelled else { return }
        // Nor is a load stopped on its way to another app, which WebKit
        // reports as interrupted (102) when it had already begun.
        let nsError = error as NSError
        if leftLoadToApp, nsError.domain == "WebKitErrorDomain", nsError.code == 102 { return }
        FailureLog.record(error)
        loadError = error
    }
}

extension ArticleBrowserModel: WKUIDelegate {
    // A link that asks for a new window opens here: this browser has only one.
    func webView(
        _ webView: WKWebView,
        createWebViewWith configuration: WKWebViewConfiguration,
        for navigationAction: WKNavigationAction,
        windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        webView.load(navigationAction.request)
        return nil
    }
}

struct ArticleBrowserView: View {
    @State private var model: ArticleBrowserModel
    /// What the comments or the bookmark editor is open for: the entry, from
    /// the bar's buttons, or the page shown, from the menu.
    @State private var commentsItem: FeedItem?
    @State private var bookmarkItem: FeedItem?
    @State private var isShowingZoom = false
    /// Whether the page is wider than it is tall, which with a vertical bar
    /// tells iPhone Duo's inner display held sideways from its outer display.
    @State private var isWide = false
    /// Whether the page has taken the whole screen, in place of the vertical
    /// bar, on iPhone Duo's inner display held sideways.
    @State private var isFullScreen = false
    /// Whether the reader has put the bars away, so that a page that fills
    /// its window, such as a web comic viewer enlarged in place, has the whole
    /// screen. Unlike a page's own full screen, the page plays no part: many
    /// viewers enlarge without asking for it.
    ///
    /// Only on iPhone Duo's inner display, where turning the screen or folding
    /// it is a natural way back. Elsewhere going back to the list would be the
    /// only one, and the wish to read a page without the bars is rare.
    @State private var hidesBars = false
    @State private var screen = ScreenState()

    /// Whether the bars are away, put there by the reader or by the page's
    /// own full screen. Unlike the reader's, the page's holds when the screen
    /// turns or folds: a swipe down ends it anywhere.
    private var barsAway: Bool { hidesBars || model.isPageFullScreen }
    @Environment(ReadHistoryStore.self) private var readHistory
    @Environment(\.openURL) private var openURL

    init(entry: FeedItem) {
        _model = State(initialValue: ArticleBrowserModel(entry: entry))
    }

    /// Where the bar's buttons go.
    private enum BarLayout {
        /// Along the bottom, closing included, where a thumb reaches them.
        case bottom
        /// In the vertical bar at the side: closing and the page chevrons at
        /// its top, the rest at its foot.
        case side
        /// On iPhone Duo's inner display held sideways, the page takes the
        /// whole screen, so that its middle is the screen's: no status bar,
        /// no bar at the top, and the buttons along the bottom.
        case fullScreen
    }

    var body: some View {
        VerticalBarReader { barsMayBeVertical in
            browser(layout: isFullScreen ? .fullScreen : barsMayBeVertical ? .side : .bottom)
                .onChange(of: [barsMayBeVertical, isWide], initial: true) {
                    // Turning the vertical bar off also tells this screen there
                    // is none, so the full screen holds until the screen turns
                    // upright or folds, rather than handing back to the side.
                    if !isWide {
                        isFullScreen = false
                    } else if barsMayBeVertical {
                        isFullScreen = true
                    }
                }
        }
    }

    /// The screen edges the page runs out to, past the safe area. The web
    /// view's frame is where the page shows, so that WebKit lays the page out
    /// in the space it really has rather than being told what covers it.
    ///
    /// - The bottom edge always: the page runs on under the bottom bar and the
    ///   home indicator, and the bar hides as the reader scrolls down.
    /// - The top edge where nothing is up there: on iPhone Duo's outer display
    ///   the status bar sits in the vertical bar, and on the inner display held
    ///   sideways, or with the bars put away, it is hidden. On an iPhone and the
    ///   inner display held upright the page starts below the status bar.
    /// - The sides except beside the vertical bar on the outer display, where
    ///   the page keeps out from under it. Run under it, with the layout
    ///   viewport narrowed through `obscuredContentInsets`, pages came out wider
    ///   than the space left to them, or slid under the bar.
    private func pageEdges(layout: BarLayout) -> Edge.Set {
        if barsAway || layout == .fullScreen {
            return .all
        }
        return layout == .side ? [.top, .bottom] : [.bottom, .horizontal]
    }

    private func browser(layout: BarLayout) -> some View {
        // The toolbar goes through the navigation container, not a hand-made bar,
        // because that is what lets iPhone Duo lay it out vertically and leave the
        // height to the page. There is no title for the same reason: on iPhone Duo
        // it would take a bar of its own, and the page shows its title anyway.
        WebViewContainer(webView: model.webView)
            .ignoresSafeArea(edges: pageEdges(layout: layout))
            .onGeometryChange(for: Bool.self) { $0.size.width > $0.size.height } action: { isWide = $0 }
            .background(EdgeOnlyPopGesture(isPopEnabled: !model.isPageFullScreen))
            .overlay(alignment: .top) {
                // At the top of the page, which on iPhone Duo's outer display
                // is the screen's top, above the empty navigation bar's slot.
                if model.isLoading {
                    ProgressView(value: model.progress).progressViewStyle(.linear)
                        .ignoresSafeArea(edges: .top)
                }
            }
            .overlay {
                if let error = model.loadError {
                    ContentUnavailableView {
                        Label("記事を読み込めませんでした", systemImage: "wifi.exclamationmark")
                    } description: {
                        Text(error.localizedDescription)
                    } actions: {
                        Button("再読み込み") { model.reload() }
                            .buttonStyle(.bordered)
                    }
                    .background(.background)
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            // The entry, not the page shown, so that following links inside the
            // article still marks the row it was opened from.
            .onAppear { readHistory.markRead(model.entry.link) }
            .task(id: model.pageItem?.link) { await model.loadCounts(of: model.pageItem?.link) }
            .background(ScreenReader { state in
                // Turning the screen or folding it brings the bars back, the way
                // the bars come and go with the screen's layout anyway.
                if !state.isUnfolded || (screen.windowSize != nil && state.windowSize != screen.windowSize) {
                    hidesBars = false
                }
                screen = state
            })
            .onChange(of: barsAway, initial: true) { model.extendsToBottomEdge(barsAway) }
            .backButtonReplaced()
            .verticalBarDisabled(layout == .fullScreen || barsAway)
            // Only the vertical bar uses the navigation bar. Elsewhere every
            // button is in the bottom bar, and an empty bar at the top would
            // only push the page down, or on iPhone Duo leave a slot of its own.
            .toolbar(layout != .side || barsAway ? .hidden : .automatic, for: .navigationBar)
            // The tabs are for the lists; the browser's own buttons take
            // their place.
            .toolbar(.hidden, for: .tabBar)
            // A bar along the bottom gets out of the way while the reader
            // scrolls down, uncovering the foot of the page and anything the
            // page keeps there. The vertical bar takes no height from the page.
            .toolbar(
                barsAway || (layout != .side && model.isScrollingDown) ? .hidden : .automatic,
                for: .bottomBar
            )
            .animation(.default, value: model.isScrollingDown)
            .animation(.default, value: barsAway)
            .statusBarHidden(layout == .fullScreen || barsAway)
            // The home indicator fades while the page reads on its own.
            .persistentSystemOverlays(model.isPageFullScreen ? .hidden : .automatic)
            .toolbar {
                switch layout {
                case .bottom, .fullScreen:
                    if #available(iOS 26.0, *) {
                        // Closing is a glass of its own, apart from the page
                        // chevrons, as the system's back button is.
                        ToolbarItem(placement: .bottomBar) {
                            CloseButton()
                        }
                        ToolbarSpacer(.fixed, placement: .bottomBar)
                        ToolbarItemGroup(placement: .bottomBar) {
                            pageButtons
                        }
                        ToolbarSpacer(.flexible, placement: .bottomBar)
                        ToolbarItemGroup(placement: .bottomBar) {
                            entryButtons
                        }
                    } else {
                        ToolbarItemGroup(placement: .bottomBar) {
                            CloseButton()
                            pageButtons
                            Spacer()
                            entryButtons
                        }
                    }
                case .side:
                    if #available(iOS 26.0, *) {
                        ToolbarItem(placement: .topBarLeading) {
                            CloseButton()
                        }
                        ToolbarSpacer(.fixed, placement: .topBarLeading)
                        ToolbarItemGroup(placement: .topBarLeading) {
                            pageButtons
                        }
                    } else {
                        ToolbarItemGroup(placement: .topBarLeading) {
                            CloseButton()
                            pageButtons
                        }
                    }
                    ToolbarItemGroup(placement: .bottomBar) {
                        entryButtons
                    }
                }
            }
            .sheet(item: $commentsItem) { item in
                NavigationStack {
                    // Closes itself, with a button among its own at the bottom.
                    // The list already told the entry's count; the page's
                    // may still be on its way.
                    EntryDetailView(
                        entry: item,
                        bookmarkCount: item == model.entry ? item.bookmarkCount : model.counts[item.link]?.bookmarks
                    )
                }
                // Just short of full height, where iOS 26 still draws the
                // sheet in Liquid Glass with its grabber; at full height it
                // turns opaque and anchors to the screen's edges.
                .presentationDetents([.fraction(0.94)])
                .presentationDragIndicator(.visible)
                // Centred, so that on iPhone Duo's inner display the system
                // lays the sheet's bar along the bottom, as on an iPhone; a
                // sheet at the trailing edge would take a vertical bar. The
                // outer display keeps its vertical bar either way.
                .centeredPresentation()
            }
            .sheet(item: $bookmarkItem) { item in
                NavigationStack {
                    BookmarkEditorView(url: item.link, title: item.title)
                }
            }
            .sheet(isPresented: $isShowingZoom) {
                NavigationStack {
                    SiteZoomView(model: model)
                }
            }
    }

    @ViewBuilder
    private var pageButtons: some View {
        // Chevrons, as in Safari. The button back to the list is a cross, so
        // that the two are not mistaken for each other.
        Button("前のページ", systemImage: "chevron.backward") { model.goBack() }
            .disabled(!model.canGoBack)
        Button("次のページ", systemImage: "chevron.forward") { model.goForward() }
            .disabled(!model.canGoForward)
    }

    @ViewBuilder
    private var entryButtons: some View {
        // The entry's bookmark count on the button, as Hatena's own app shows
        // it, so that the reader can tell how lively the comments are before
        // opening them. A count of zero shows no badge.
        Button("ブコメを見る", systemImage: "text.bubble") { commentsItem = model.entry }
            .badge(model.entry.bookmarkCount)
            // Off while the zoom's sheet is up: it leaves the page in reach,
            // and on iPhone Duo's outer display the bar too, but a second
            // sheet cannot open over it.
            .disabled(isShowingZoom)
        // The entry, like the read mark: a link followed inside the article is
        // not what the user is bookmarking from the list. The menu has the
        // page shown.
        Button("ブクマする", systemImage: "bookmark") { bookmarkItem = model.entry }
            .disabled(isShowingZoom)
        // An iPhone's width holds no more than three buttons here: with a
        // fourth, iOS folds them all into a menu of its own. So sharing, and
        // the settings for the page, share one menu.
        moreMenu
        // The inner display is wide enough for one more button along the
        // bottom, upright or sideways; an iPhone's width is not.
        if screen.isUnfolded {
            Button("全画面", systemImage: "arrow.up.left.and.arrow.down.right") { hidesBars = true }
        }
    }
}

extension ArticleBrowserView {
    /// Taking the page elsewhere, then Hatena Bookmark for the page shown, then
    /// how it is shown: Reader, its zoom and whether the site sends its desktop
    /// pages, the last two kept for the site, like Safari's page menu. Sharing
    /// comes first, nearest the button, as the one used most.
    ///
    /// Everything here is about the page shown, where the bar's buttons are
    /// about the entry opened from the list. The titles of the two that the
    /// bar has as well say so.
    ///
    /// The zoom shown and stepped is the one in use: desktop pages keep
    /// their own.
    private var moreMenu: some View {
        let display = model.siteDisplay
        let page = model.pageItem
        let smaller = SiteDisplay.zoom(below: model.zoom)
        let larger = SiteDisplay.zoom(above: model.zoom)
        return Menu {
            Section {
                ShareLink(item: model.pageURL ?? model.entry.link) {
                    Label("共有", systemImage: "square.and.arrow.up")
                }
                Button("ブラウザで開く", systemImage: "safari") { openURL(model.pageURL ?? model.entry.link) }
                // A universal link, the only way left into Hatena's app since
                // it dropped its URL scheme. Without the app, the same page
                // opens in the browser.
                Button("はてなブックマークで開く", systemImage: "b.square") {
                    if let url = page.flatMap({ EntryAddress.entryPage(for: $0.link) }) { openURL(url) }
                }
                .disabled(page == nil)
            }
            Section {
                Button { commentsItem = page } label: {
                    // A second text is the menu item's subtitle.
                    Text("このページのブコメを見る")
                    if let counts = page.flatMap({ model.counts[$0.link] }) {
                        Text("コメント \(counts.comments) 件・\(counts.bookmarks) users")
                    }
                    Image(systemName: "text.bubble")
                }
                Button("このページをブクマする", systemImage: "bookmark") { bookmarkItem = page }
            }
            .disabled(page == nil)
            Section {
                Button("リーダーで表示", systemImage: "doc.plaintext") { model.showReader() }
                    .disabled(page == nil)
                ControlGroup {
                    // The menu stays open while the reader steps the zoom and
                    // watches the page behind it change.
                    Button("縮小", systemImage: "textformat.size.smaller") { if let smaller { model.setZoom(smaller) } }
                        .disabled(smaller == nil)
                        .menuActionDismissBehavior(.disabled)
                    Button(model.zoom.zoomPercent) { model.resetZoom() }
                        .accessibilityLabel("デフォルトの倍率に戻す")
                        .accessibilityValue(model.zoom.zoomPercent)
                        .disabled(!model.hasOwnZoom)
                        .menuActionDismissBehavior(.disabled)
                    Button("拡大", systemImage: "textformat.size.larger") { if let larger { model.setZoom(larger) } }
                        .disabled(larger == nil)
                        .menuActionDismissBehavior(.disabled)
                }
                // The steps are small, so a zoom far from this one is quicker
                // to reach with a slider.
                Button("表示倍率を調整", systemImage: "slider.horizontal.3") { isShowingZoom = true }
                if display.prefersDesktop {
                    Button("モバイル用 Web サイトを表示", systemImage: "iphone") { model.togglePrefersDesktop() }
                } else {
                    Button("デスクトップ用 Web サイトを表示", systemImage: "desktopcomputer") { model.togglePrefersDesktop() }
                }
            }
        } label: {
            Label("その他", systemImage: "ellipsis")
        }
        .disabled(isShowingZoom)
    }
}

/// What the browser needs to know about the screen it is on.
private struct ScreenState: Equatable {
    var windowSize: CGSize?
    /// Whether iPhone Duo is open, so that the page is on its inner display.
    var isUnfolded = false
}

/// Reports the window's size and the state of iPhone Duo's hinge. The window,
/// not the page, because putting the bars away changes the page's size too.
/// The hinge, not the device's model, so that the inner display is told by
/// the context the page is in, as Apple's iPhone Duo guidance asks; other
/// iPhones have none, and count as folded.
private struct ScreenReader: UIViewRepresentable {
    let onChange: (ScreenState) -> Void

    func makeUIView(context: Context) -> Probe { Probe(onChange: onChange) }
    func updateUIView(_ uiView: Probe, context: Context) { uiView.onChange = onChange }

    final class Probe: UIView {
        var onChange: (ScreenState) -> Void
        private var state = ScreenState()

        init(onChange: @escaping (ScreenState) -> Void) {
            self.onChange = onChange
            super.init(frame: .zero)
            isUserInteractionEnabled = false
            if #available(iOS 27.1, *) {
                addInteraction(UIHingeInteraction { [weak self] _, update in
                    let status = update.hinge?.status
                    self?.change { $0.isUnfolded = status == .partiallyOpen || status == .fullyOpen }
                })
            }
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            reportWindowSize()
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            reportWindowSize()
        }

        private func reportWindowSize() {
            guard let window else { return }
            change { $0.windowSize = window.bounds.size }
        }

        private func change(_ update: (inout ScreenState) -> Void) {
            var next = state
            update(&next)
            guard next != state else { return }
            state = next
            // Not during layout, which SwiftUI may be in the middle of.
            DispatchQueue.main.async { [onChange] in onChange(next) }
        }
    }
}

private struct WebViewContainer: UIViewRepresentable {
    let webView: WKWebView

    func makeUIView(context: Context) -> WKWebView { webView }
    func updateUIView(_ uiView: WKWebView, context: Context) {}
}

/// Notes when the reader taps the page. It never recognizes, so the page and
/// the web view's own gestures carry on as if it were not there.
private final class TapObserver: UIGestureRecognizer {
    /// How far a finger may move and still be tapping rather than scrolling.
    private static let moveTolerance: CGFloat = 10

    /// When the last tap ended, in time since the device started.
    var lastTap: TimeInterval? {
        didSet { appWasMissing = false }
    }
    /// Whether that tap tried to open another app and could not.
    var appWasMissing = false
    private var start: CGPoint?

    init() {
        super.init(target: nil, action: nil)
        cancelsTouchesInView = false
        delaysTouchesBegan = false
        delaysTouchesEnded = false
    }

    // WebKit's own tap would otherwise end this one before it sees the finger lift.
    override func canBePrevented(by preventingGestureRecognizer: UIGestureRecognizer) -> Bool { false }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        guard touches.count == 1, let touch = touches.first, start == nil else {
            state = .failed
            return
        }
        start = touch.location(in: nil)
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let start, let point = touches.first?.location(in: nil) else { return }
        if hypot(point.x - start.x, point.y - start.y) > Self.moveTolerance {
            state = .failed
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        if let touch = touches.first { lastTap = touch.timestamp }
        state = .failed
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        state = .failed
    }

    override func reset() {
        super.reset()
        start = nil
    }
}

/// The browser's web view. Its frame is where the page shows, so that apart
/// from the bottom bar, which the page runs on under, nothing covers it.
final class ArticleWebView: WKWebView, UIGestureRecognizerDelegate {
    /// Told when the page's own full screen starts or ends, whether the page
    /// or the reader's swipe ended it.
    var onPageFullScreenChange: ((Bool) -> Void)?
    private(set) var isPageFullScreen = false
    private lazy var dismissPan: UIPanGestureRecognizer = {
        let pan = UIPanGestureRecognizer(target: self, action: #selector(dismissPanChanged(_:)))
        pan.delegate = self
        pan.name = "PageFullScreenDismiss"
        // The page goes on getting the touches, as with WebKit's full screen.
        pan.cancelsTouchesInView = false
        pan.isEnabled = false
        return pan
    }()
    private let tapObserver = TapObserver()

    /// The time since the reader last tapped the page, or nil when they have
    /// not, or when that tap already opened another app.
    var timeSinceTap: TimeInterval? {
        tapObserver.lastTap.map { ProcessInfo.processInfo.systemUptime - $0 }
    }

    /// Whether the last tap tried to open another app and could not.
    var appWasMissing: Bool {
        get { tapObserver.appWasMissing }
        set { tapObserver.appWasMissing = newValue }
    }

    func forgetTap() { tapObserver.lastTap = nil }

    init() {
        let configuration = WKWebViewConfiguration()
        // The main frame's full screen is the browser's own, below. A frame
        // inside the page, such as an embedded player, keeps WebKit's, which
        // moves the web view into a window of its own over the bars.
        configuration.preferences.isElementFullscreenEnabled = true
        // As in Safari. Off, as it is by default on iPhone, a video marked
        // `playsinline`, such as an ad that starts by itself, takes over the
        // whole screen as it starts.
        configuration.allowsInlineMediaPlayback = true
        let handler = PageFullScreenMessageHandler()
        configuration.userContentController.add(handler, contentWorld: .page, name: PageFullScreen.messageName)
        super.init(frame: .zero, configuration: configuration)
        handler.webView = self
        installUserScripts()
        if #available(iOS 26.0, *) {
            // The scroll view's insets are set by hand below. Left to the
            // system they would also take in the safe area this web view
            // keeps from pages, and WebKit would take them as obscured.
            scrollView.contentInsetAdjustmentBehavior = .never
            scrollView.automaticallyAdjustsScrollIndicatorInsets = false
            // Set, even to nothing, so that WebKit does not read the obscured
            // insets from the scroll view. Given the bottom bar's height, it
            // painted the strip in the colour of a page's fixed footer, such
            // as an empty ad slot, and the page stopped short of the bar.
            obscuredContentInsets = .zero
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    // What pages with `viewport-fit=cover` read as the safe area.
    override var safeAreaInsets: UIEdgeInsets {
        var insets = super.safeAreaInsets
        if #available(iOS 26.0, *) {
            // The frame already starts where the page should. What is left
            // above it is an empty navigation bar's slot, which iPhone Duo
            // keeps at the top after moving the bar to the side.
            insets.top = 0
            if extendsToBottomEdge {
                insets.bottom = 0
            }
        }
        return insets
    }

    /// Lets the page run to the screen's bottom edge, under the home
    /// indicator, while the bars are away. Kept clear of it, a page that
    /// fills its window, such as a web comic viewer, ended short of the edge,
    /// with a strip of the page's background below it.
    var extendsToBottomEdge = false {
        didSet {
            guard extendsToBottomEdge != oldValue else { return }
            setNeedsLayout()
        }
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        setNeedsLayout()
    }

    // On the view that holds the web view rather than on the web view: WebKit
    // holds back gestures inside it while a page handles the touches itself,
    // as a comic viewer does to turn its pages. WebKit's own swipe sits on the
    // view around the page in the same way.
    override func didMoveToSuperview() {
        super.didMoveToSuperview()
        dismissPan.view?.removeGestureRecognizer(dismissPan)
        superview?.addGestureRecognizer(dismissPan)
        tapObserver.view?.removeGestureRecognizer(tapObserver)
        superview?.addGestureRecognizer(tapObserver)
    }

    override func safeAreaInsetsDidChange() {
        super.safeAreaInsetsDidChange()
        // The bottom bar coming and going changes only the safe area.
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        // The given viewport is worked out from the web view's width, as the screen
        // turns or iPhone Duo opens.
        if bounds.width != zoomWidth || widensDesktopPages != zoomWidened, bounds.width > 0 {
            updateZoom()
        }
        guard #available(iOS 26.0, *) else { return }
        // The bar's height only, not the home indicator's: the scroll view
        // lets the end of the page go past where WebKit keeps a fixed footer,
        // which then rose off the bottom edge with a strip of page below it.
        let insets = UIEdgeInsets(top: 0, left: 0, bottom: coveredBottom, right: 0)
        // Clear of the screen's rounded corners.
        let indicatorInsets = UIEdgeInsets(top: super.safeAreaInsets.top, left: 0, bottom: safeAreaInsets.bottom, right: 0)
        if scrollView.contentInset != insets {
            scrollView.contentInset = insets
        }
        if scrollView.verticalScrollIndicatorInsets != indicatorInsets {
            scrollView.verticalScrollIndicatorInsets = indicatorInsets
        }
    }

    /// How far the bottom bar reaches above the screen's own safe area, so
    /// that the end of the page can scroll clear of the bar.
    private var coveredBottom: CGFloat {
        let bottom = safeAreaInsets.bottom
        guard let window else { return bottom }
        let screenBottom = convert(CGPoint(x: 0, y: bounds.maxY), to: window).y
            - (window.bounds.height - window.safeAreaInsets.bottom)
        return max(0, bottom - max(0, screenBottom))
    }

    // MARK: The site's display settings

    /// How the site shown is to be displayed, and the width the page's
    /// viewport was last worked out from.
    private var display = SiteDisplay.standard
    private var zoomWidth: CGFloat = 0
    private var zoomWidened = false

    /// Desktop pages are laid out at the desktop width only where the screen
    /// is of regular width, such as iPhone Duo's inner one.
    var widensDesktopPages: Bool {
        traitCollection.horizontalSizeClass == .regular
    }

    /// Before a page loads in the main frame: asks its site for desktop or
    /// mobile pages, and readies its zoom, as the reader chose for the site.
    /// WebKit takes the choice of pages from the main frame only; frames
    /// inside the page follow it.
    func prepare(for navigationAction: WKNavigationAction, preferences: WKWebpagePreferences) {
        guard navigationAction.targetFrame?.isMainFrame ?? true,
              let url = navigationAction.request.url else { return }
        display = SiteDisplayStore.shared.display(for: url)
        preferences.preferredContentMode = display.prefersDesktop ? .desktop : .recommended
        installUserScripts()
    }

    /// Takes the zoom, and the desktop width, the reader chose for the site
    /// of `url` into the page shown, and into pages loaded from now on.
    func applySiteZoom(for url: URL?) {
        guard let url else { return }
        display = SiteDisplayStore.shared.display(for: url)
        updateZoom()
    }

    private func updateZoom() {
        zoomWidth = bounds.width
        zoomWidened = widensDesktopPages
        evaluateJavaScript(PageZoom.updateScript(viewport: viewport), in: nil, in: PageZoom.world)
        installUserScripts()
    }

    private var viewport: Viewport? {
        display.viewport(forViewWidth: Double(bounds.width), widensDesktopPages: widensDesktopPages)
    }

    /// The scripts for documents loaded from now on. The zoom's carries the
    /// viewport, so it is put in again whenever that changes.
    private func installUserScripts() {
        let controller = configuration.userContentController
        controller.removeAllUserScripts()
        controller.addUserScript(PageFullScreen.userScript)
        controller.addUserScript(PageZoom.userScript(viewport: viewport))
    }

    // MARK: The page's own full screen

    func pageDidChangeFullScreen(_ isFullScreen: Bool) {
        guard isFullScreen != isPageFullScreen else { return }
        isPageFullScreen = isFullScreen
        dismissPan.isEnabled = isFullScreen
        // A swipe from the edge turns the comic's page, not the browser's.
        allowsBackForwardNavigationGestures = !isFullScreen
        onPageFullScreenChange?(isFullScreen)
    }

    /// Ends the page's full screen from the browser's side, and lets the page
    /// hear of it.
    func exitPageFullScreen() {
        guard isPageFullScreen else { return }
        pageDidChangeFullScreen(false)
        evaluateJavaScript(PageFullScreen.exitScript, in: nil, in: .page)
    }

    /// Forgets the full screen of a page that is going away, along with the
    /// script's state.
    func resetPageFullScreen() {
        pageDidChangeFullScreen(false)
    }

    /// How far the finger travels, as a share of half the screen, before
    /// letting go leaves the full screen.
    private static let dismissProgress: CGFloat = 0.25
    /// A flick down this fast leaves however short it was.
    private static let dismissVelocity: CGFloat = 600

    override func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard gestureRecognizer === dismissPan else {
            return super.gestureRecognizerShouldBegin(gestureRecognizer)
        }
        let velocity = dismissPan.velocity(in: self)
        guard velocity.y > 0, velocity.y > abs(velocity.x) else { return false }
        // Zoomed in, a swipe down moves around the page, until its top.
        let zoomed = scrollView.zoomScale > scrollView.minimumZoomScale + 0.01
        return !zoomed || scrollView.contentOffset.y <= -scrollView.adjustedContentInset.top + 1
    }

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        gestureRecognizer === dismissPan
    }

    @objc private func dismissPanChanged(_ pan: UIPanGestureRecognizer) {
        let distance = max(0, pan.translation(in: self).y)
        let progress = min(1, distance / max(1, bounds.height / 2))
        switch pan.state {
        case .changed:
            // The page follows the finger and shrinks a little, as it does
            // leaving WebKit's full screen, so the swipe shows where it leads.
            let scale = 1 - progress * 0.15
            transform = CGAffineTransform(translationX: 0, y: distance).scaledBy(x: scale, y: scale)
        case .ended:
            let leaves = progress > Self.dismissProgress || pan.velocity(in: self).y > Self.dismissVelocity
            if leaves {
                exitPageFullScreen()
            }
            settle()
        case .cancelled, .failed:
            settle()
        default:
            break
        }
    }

    private func settle() {
        UIView.animate(withDuration: 0.25, delay: 0, usingSpringWithDamping: 1, initialSpringVelocity: 0) {
            self.transform = .identity
        }
    }
}

/// Leaves going back to the list to a swipe from the screen's leading edge.
/// Since iOS 26 a navigation stack also goes back on a swipe that starts
/// anywhere, which takes the swipes of pages that use them themselves, such as
/// maps and carousels.
///
/// While the page has the whole screen, the edge swipe goes too: it belongs to
/// the page, as a web comic viewer turns its pages with it.
private struct EdgeOnlyPopGesture: UIViewControllerRepresentable {
    var isPopEnabled = true

    func makeUIViewController(context: Context) -> Controller { Controller() }
    func updateUIViewController(_ uiViewController: Controller, context: Context) {
        uiViewController.isPopEnabled = isPopEnabled
    }

    final class Controller: UIViewController {
        var isPopEnabled = true {
            didSet {
                guard isPopEnabled != oldValue else { return }
                navigationController?.interactivePopGestureRecognizer?.isEnabled = isPopEnabled
            }
        }

        override func loadView() {
            view = UIView()
            view.isUserInteractionEnabled = false
        }

        override func viewWillAppear(_ animated: Bool) {
            super.viewWillAppear(animated)
            setContentPopEnabled(false)
        }

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            // The navigation controller may be reachable only once on screen.
            setContentPopEnabled(false)
        }

        override func viewWillDisappear(_ animated: Bool) {
            super.viewWillDisappear(animated)
            // The rest of the stack keeps the system's behaviour.
            setContentPopEnabled(true)
            navigationController?.interactivePopGestureRecognizer?.isEnabled = true
        }

        private func setContentPopEnabled(_ isEnabled: Bool) {
            guard #available(iOS 26.0, *) else { return }
            navigationController?.interactiveContentPopGestureRecognizer?.isEnabled = isEnabled
        }
    }
}
