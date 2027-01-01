import HatenaFeed
import SwiftUI

/// The app's two lists, each in a tab with a navigation stack of its own, so
/// that going back and forth keeps where each one was. The system puts the
/// tab bar along the bottom, or at the foot of the vertical bar on iPhone Duo.
struct RootView: View {
    private enum AppTab {
        case hotEntries
        case myBookmarks
    }

    @State private var selection = AppTab.hotEntries
    @State private var isShowingSettings = false
    /// Bumped when the tab on show is tapped again, which takes its list back
    /// to the top.
    @State private var hotEntriesReselections = 0
    @State private var myBookmarksReselections = 0

    var body: some View {
        TabView(selection: tappedTab) {
            EntryStack {
                HomeView(isShowingSettings: $isShowingSettings, reselections: hotEntriesReselections)
            }
            .tabItem { Label("ホットエントリー", systemImage: "flame") }
            .tag(AppTab.hotEntries)

            EntryStack {
                MyBookmarkListView(isShowingSettings: $isShowingSettings, reselections: myBookmarksReselections)
            }
            // A person rather than a bookmark, which stands for bookmarking
            // an entry on the buttons elsewhere.
            .tabItem { Label("マイブックマーク", systemImage: "person.crop.circle") }
            .tag(AppTab.myBookmarks)
        }
        .sheet(isPresented: $isShowingSettings) {
            NavigationStack {
                SettingsView()
            }
        }
    }

    /// The selection, told apart from a second tap: the tab bar sets the same
    /// tab again when it is tapped while on show.
    private var tappedTab: Binding<AppTab> {
        Binding {
            selection
        } set: { tab in
            guard tab == selection else {
                selection = tab
                return
            }
            switch tab {
            case .hotEntries: hotEntriesReselections += 1
            case .myBookmarks: myBookmarksReselections += 1
            }
        }
    }
}

/// A navigation stack whose lists open entries in the in-app browser.
private struct EntryStack<Root: View>: View {
    @ViewBuilder let root: Root
    @State private var path = NavigationPath()

    var body: some View {
        NavigationStack(path: $path) {
            root
                .navigationDestination(for: FeedItem.self) { item in
                    ArticleBrowserView(entry: item)
                }
        }
        .environment(\.openEntryFromPreview, OpenEntryFromPreviewAction(openFromPreview))
    }

    /// Opens the article beneath a preview that is already filling the screen.
    private func openFromPreview(_ item: FeedItem) {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) { path.append(item) }
    }
}

/// The settings, which cover the whole app: at the top on the right, or at
/// the top of a vertical bar, on the first screen of every tab.
struct SettingsToolbarItem: ToolbarContent {
    @Binding var isShowingSettings: Bool

    var body: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            Button("設定", systemImage: "gearshape") { isShowingSettings = true }
        }
    }
}

/// Whether the user's own comments in My bookmarks show their picture, set in
/// Settings for those who would rather not see it.
enum AccountIconSetting {
    /// Named for the button to My bookmarks, which once showed it too.
    static let key = "showsAccountIconOnMyBookmarks"
    static let defaultValue = true
}
