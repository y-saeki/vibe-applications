import Foundation
import PageDisplay
import WebKit

/// The page zoom the reader chose for a site, and the desktop width for a
/// site shown as on a desktop, played through the page's viewport rather
/// than `WKWebView.pageZoom`. `SiteDisplay.viewport(forViewWidth:)` works out
/// the viewport.
///
/// `pageZoom` works like CSS `zoom` on the whole page: on iOS it enlarges the
/// page without laying it out again, so a page sized to the screen ran off its
/// right edge. Instead the script tells the page its viewport is narrower by
/// the zoom, `width / zoom`, and to start at that zoom, so the page lays out
/// for the narrower width and is then scaled up to fill the screen. Text wraps
/// as it would on a smaller phone, as with Safari's own page zoom.
///
/// The page's own viewport settings are set aside while zoomed, including
/// `maximum-scale` and `user-scalable`, which would otherwise hold the zoom at
/// 1. Going back to the page's own viewport puts them back. A page that rewrites its viewport
/// later is zoomed again, and what it wrote becomes what 100% goes back to.
///
/// WebKit lays the page out again for a new viewport without a `resize` event,
/// so a page that sized something by script would keep the old width. The
/// script sends the event itself when the zoom of the page shown changes.
///
/// In a content world of its own, so the page can neither see nor call it.
enum PageZoom {
    static let world = WKContentWorld.world(name: "tenabuku-page-zoom")

    /// The script for documents loaded from now on, starting with
    /// `viewport`, or the page's own for nil.
    static func userScript(viewport: Viewport?) -> WKUserScript {
        WKUserScript(
            source: source + "\nwindow.__tenabukuZoom.set(\(argument(viewport)));",
            injectionTime: .atDocumentStart,
            forMainFrameOnly: true,
            in: world
        )
    }

    /// Changes the viewport of the page shown.
    static func updateScript(viewport: Viewport?) -> String {
        "window.__tenabukuZoom && window.__tenabukuZoom.change(\(argument(viewport)))"
    }

    private static func argument(_ viewport: Viewport?) -> String {
        guard let viewport else { return "null" }
        return "{ width: \(viewport.width), scale: \(viewport.scale) }"
    }

    private static let source = #"""
    (() => {
      if (window.__tenabukuZoom) return;
      // The viewport to give the page, or null for the page's own.
      let viewport = null;
      // What each of the page's own viewport tags asked for, kept while this
      // script writes over it.
      const originals = new Map();
      // The viewport this script added to a page that has none.
      let added = null;
      let written = null;
      let writing = false;
      // The widths the page last had a `resize` for, or had to begin with.
      let knownWidths = null;
      let watchUntil = 0;
      let watching = false;

      const widths = () => `${document.documentElement?.clientWidth} ${window.innerWidth}`;
      // Noted before the page's own listeners run, for WebKit's events too, so
      // that turning the device does not send a second one.
      window.addEventListener('resize', () => { knownWidths = widths(); }, true);

      // WebKit takes the new viewport some frames after it is written, and
      // may change the two widths in different ones.
      function watchWidths() {
        if (widths() !== knownWidths) window.dispatchEvent(new Event('resize'));
        if (performance.now() < watchUntil) {
          requestAnimationFrame(watchWidths);
        } else {
          watching = false;
        }
      }

      const ownTags = () => Array.from(document.querySelectorAll('meta[name="viewport" i]'))
        .filter((meta) => meta !== added);

      function apply() {
        const tags = ownTags();
        // A tag the page added or rewrote: what it holds now is the page's.
        for (const meta of tags) {
          const content = meta.getAttribute('content');
          if (!originals.has(meta) || content !== written) originals.set(meta, content);
        }
        for (const meta of Array.from(originals.keys())) {
          if (!meta.isConnected) originals.delete(meta);
        }
        writing = true;
        try {
          const zoomed = viewport !== null;
          const content = zoomed ? `width=${viewport.width}, initial-scale=${viewport.scale}` : null;
          // WebKit follows the last viewport tag, and pages often add theirs
          // after the script has run, so every one of the page's is written.
          for (const [meta, original] of originals) {
            const value = zoomed ? content : original;
            if (value === null) meta.removeAttribute('content');
            else if (meta.getAttribute('content') !== value) meta.setAttribute('content', value);
          }
          if (zoomed && tags.length === 0) {
            if (!added && document.head) {
              added = document.createElement('meta');
              added.setAttribute('name', 'viewport');
              document.head.appendChild(added);
            }
            if (added && added.getAttribute('content') !== content) added.setAttribute('content', content);
          } else if (added) {
            added.remove();
            added = null;
          }
          written = content;
        } finally {
          writing = false;
        }
      }

      new MutationObserver(() => { if (!writing) apply(); }).observe(document, {
        subtree: true,
        childList: true,
        attributes: true,
        attributeFilter: ['content'],
      });

      window.__tenabukuZoom = {
        set(newViewport) {
          viewport = newViewport;
          apply();
        },
        // As `set`, for a page already shown, which is told of its new width.
        change(newViewport) {
          if (!watching) knownWidths = widths();
          this.set(newViewport);
          watchUntil = performance.now() + 500;
          if (!watching) {
            watching = true;
            requestAnimationFrame(watchWidths);
          }
        },
      };
    })();
    """#
}
