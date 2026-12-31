import SafariServices
import UIKit

/// Shows a page in Safari's Reader. WKWebView has no Reader of its own, so
/// the page opens again in the system's Safari screen over the browser, which
/// goes straight to Reader where Safari can make one of the page.
@MainActor
enum ReaderPresenter {
    /// `url` must be http or https; Safari's screen raises an exception for
    /// anything else.
    ///
    /// Presented through UIKit rather than from a SwiftUI sheet: Apple asks
    /// that this controller is never embedded in another.
    static func present(_ url: URL, over view: UIView) {
        guard var presenter = view.window?.rootViewController else { return }
        while let presented = presenter.presentedViewController, !presented.isBeingDismissed {
            presenter = presented
        }
        let configuration = SFSafariViewController.Configuration()
        configuration.entersReaderIfAvailable = true
        let safari = SFSafariViewController(url: url, configuration: configuration)
        safari.dismissButtonStyle = .close
        presenter.present(safari, animated: true)
    }
}
