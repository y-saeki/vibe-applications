import UIKit
import WebKit

/// A page's own full screen, such as a web comic viewer's button, played by
/// the browser rather than by WebKit.
///
/// WebKit's element full screen moves the web view into a window of its own,
/// which keeps a close button and the status bar over the page with no API to
/// hide them. Instead a script answers the page's Fullscreen API calls: it
/// lifts the element into the top layer, sized to the viewport, and tells the
/// browser, which puts its bars and the status bar away and lets the page take
/// the whole screen. A swipe down, like WebKit's, brings everything back.
///
/// Only in the main frame. A frame inside the page, such as an embedded video
/// player, keeps WebKit's own full screen: the script there could only fill
/// the frame, not the screen.
enum PageFullScreen {
    static let messageName = "tenabukuFullscreen"

    /// Called by the browser when the reader swipes the full screen away, so
    /// that the page sees it end as it would with WebKit's.
    static let exitScript = "window.__tenabukuFullscreen && window.__tenabukuFullscreen.exit()"

    static let userScript = WKUserScript(
        source: source,
        injectionTime: .atDocumentStart,
        forMainFrameOnly: true,
        in: .page
    )

    private static let source = #"""
    (() => {
      if (window.__tenabukuFullscreen) return;
      const handler = window.webkit && window.webkit.messageHandlers
        && window.webkit.messageHandlers.tenabukuFullscreen;
      if (!handler) return;

      const attribute = 'data-tenabuku-fullscreen';
      const nativeRequest = Element.prototype.requestFullscreen;
      const nativeWebkitRequest = Element.prototype.webkitRequestFullscreen;
      let current = null;
      let addedPopover = false;
      let observer = null;

      // What WebKit's own :fullscreen style does, in the author's origin so
      // that it wins over the popover's defaults but the page's own rules
      // for the element still apply where they are more specific.
      const css = `
        [${attribute}] {
          position: fixed !important; inset: 0 !important; margin: 0 !important;
          box-sizing: border-box !important; min-width: 0 !important; max-width: none !important;
          min-height: 0 !important; max-height: none !important;
          width: 100% !important; height: 100% !important;
          transform: none !important; z-index: 2147483647 !important;
          object-fit: contain;
        }
        :where([${attribute}][popover]) {
          padding: 0; border: 0; background: transparent; color: inherit; overflow: visible;
        }
        [${attribute}]::backdrop { background: black; }
      `;

      function installStyle() {
        if (document.getElementById('__tenabuku-fullscreen-style')) return;
        const style = document.createElement('style');
        style.id = '__tenabuku-fullscreen-style';
        style.textContent = css;
        (document.head || document.documentElement).appendChild(style);
      }

      function fire(target) {
        const node = target && target.isConnected ? target : document;
        for (const type of ['fullscreenchange', 'webkitfullscreenchange']) {
          node.dispatchEvent(new Event(type, { bubbles: true, composed: true }));
        }
      }

      // The root fills the viewport already; only another element is lifted.
      function lifts(element) {
        return element !== document.documentElement && element !== document.body;
      }

      function release() {
        const element = current;
        if (!element) return null;
        current = null;
        if (observer) { observer.disconnect(); observer = null; }
        if (addedPopover) {
          try { element.hidePopover(); } catch (_) {}
          element.removeAttribute('popover');
          addedPopover = false;
        }
        element.removeAttribute(attribute);
        return element;
      }

      function end(tellBrowser) {
        const element = release();
        if (!element) return false;
        if (tellBrowser) handler.postMessage(false);
        fire(element);
        return true;
      }

      function request(element) {
        // A video keeps WebKit's player, with its own controls.
        if (element instanceof HTMLVideoElement) {
          const native = nativeRequest || nativeWebkitRequest;
          return native ? native.call(element) : Promise.reject(new TypeError('Fullscreen is not supported.'));
        }
        // As the standard asks, only in answer to the reader's own tap.
        const activation = navigator.userActivation;
        if (activation && !activation.isActive) {
          element.dispatchEvent(new Event('fullscreenerror', { bubbles: true, composed: true }));
          return Promise.reject(new TypeError('Fullscreen request denied: not triggered by user activation.'));
        }
        if (current === element) return Promise.resolve();
        if (current) release();

        current = element;
        if (lifts(element)) {
          installStyle();
          element.setAttribute(attribute, '');
          // The top layer, as WebKit's full screen uses, so that no ancestor's
          // transform, overflow or stacking holds the element back.
          if (typeof element.showPopover === 'function' && !element.hasAttribute('popover')) {
            element.setAttribute('popover', 'manual');
            addedPopover = true;
            try { element.showPopover(); } catch (_) {}
          }
        }
        // A viewer that closes by taking its element away ends the full screen.
        observer = new MutationObserver(() => {
          if (current && !current.isConnected) end(true);
        });
        observer.observe(document, { childList: true, subtree: true });
        handler.postMessage(true);
        return new Promise((resolve) => {
          requestAnimationFrame(() => { fire(element); resolve(); });
        });
      }

      function exit() {
        if (!current) return Promise.reject(new TypeError('Not in fullscreen.'));
        end(true);
        return Promise.resolve();
      }

      function define(target, name, value) {
        Object.defineProperty(target, name, { value, configurable: true, writable: true });
      }
      function getter(target, name, get) {
        Object.defineProperty(target, name, { get, configurable: true });
      }

      define(Element.prototype, 'requestFullscreen', function () { return request(this); });
      define(Element.prototype, 'webkitRequestFullscreen', function () { request(this); });
      define(Element.prototype, 'webkitRequestFullScreen', function () { request(this); });
      define(Document.prototype, 'exitFullscreen', exit);
      define(Document.prototype, 'webkitExitFullscreen', function () { exit().catch(() => {}); });
      define(Document.prototype, 'webkitCancelFullScreen', function () { exit().catch(() => {}); });
      for (const name of ['fullscreenElement', 'webkitFullscreenElement', 'webkitCurrentFullScreenElement']) {
        getter(Document.prototype, name, () => current);
      }
      for (const name of ['fullscreen', 'webkitIsFullScreen']) {
        getter(Document.prototype, name, () => current !== null);
      }
      for (const name of ['fullscreenEnabled', 'webkitFullscreenEnabled']) {
        getter(Document.prototype, name, () => true);
      }

      // Escape leaves, as it does WebKit's full screen, for a keyboard.
      document.addEventListener('keydown', (event) => {
        if (event.key === 'Escape' && current) end(true);
      }, true);

      // The browser's way out: the page hears it end, the browser already knows.
      define(window, '__tenabukuFullscreen', { exit: () => { end(false); } });
    })();
    """#
}

/// Passes the script's messages on, holding the web view weakly: the content
/// controller keeps its handlers for as long as the web view lives.
final class PageFullScreenMessageHandler: NSObject, WKScriptMessageHandler {
    weak var webView: ArticleWebView?

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.frameInfo.isMainFrame, let isFullScreen = message.body as? Bool else { return }
        MainActor.assumeIsolated {
            webView?.pageDidChangeFullScreen(isFullScreen)
        }
    }
}
