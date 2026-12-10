#if canImport(UIKit) && canImport(WebKit)
import UIKit
import WebKit

/// A WKWebView plus what the SDK tracks about the page in it. It can live off screen
/// (preloading) and later be adopted by the chat controller, which takes over the
/// navigation and UI delegates and sets `onMessage`.
///
/// While nobody has adopted it, the page is its own navigation delegate and only watches
/// for failures, so a broken preload is never shown.
final class AlmaWebPage: NSObject {
    let webView: WKWebView
    private let client: AlmaClient?
    private let relay: ScriptMessageRelay

    /// The page posted `ready` for the load in flight.
    private(set) var isReady = false
    /// The load failed, the server answered 4xx/5xx, the page posted an error, or the web
    /// content process died. Such a page is not reused.
    private(set) var hasFailed = false
    /// Set by the controller that adopts the page. Called on the main thread.
    var onMessage: ((AlmaBridgeMessage) -> Void)?

    init(client: AlmaClient?) {
        self.client = client
        relay = ScriptMessageRelay()

        let configuration = WKWebViewConfiguration()
        configuration.allowsInlineMediaPlayback = true
        configuration.dataDetectorTypes = []
        configuration.userContentController.add(relay, name: AlmaBridgeMessage.handlerName)
        #if DEBUG
        Self.installDebugConsole(on: configuration)
        #endif

        // A real size, so the page lays out as it will on screen even before it is attached.
        webView = WKWebView(frame: UIScreen.main.bounds, configuration: configuration)
        super.init()
        relay.page = self

        webView.navigationDelegate = self
        webView.isOpaque = false
        webView.backgroundColor = .clear
        webView.underPageBackgroundColor = AlmaPalette.pageBackground
        webView.scrollView.backgroundColor = .clear
        // The page handles safe areas itself (viewport-fit=cover, env(safe-area-inset-*)).
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.scrollView.alwaysBounceHorizontal = false
        webView.scrollView.showsHorizontalScrollIndicator = false
        #if DEBUG
        if #available(iOS 16.4, *) { webView.isInspectable = true }
        #endif
        if !AlmaInputAccessory.removeBar(from: webView) {
            Alma.log("could not remove the keyboard accessory bar")
        }
    }

    deinit { invalidate() }

    /// Loads with headers. Never `reload()`, which would drop them.
    func load(_ request: URLRequest) {
        isReady = false
        hasFailed = false
        webView.load(request)
    }

    /// Removes the script handlers. The page must not be used afterwards.
    func invalidate() {
        onMessage = nil
        let controller = webView.configuration.userContentController
        controller.removeScriptMessageHandler(forName: AlmaBridgeMessage.handlerName)
        #if DEBUG
        controller.removeScriptMessageHandler(forName: "almaDebug")
        #endif
        webView.stopLoading()
    }

    fileprivate func receive(_ message: AlmaBridgeMessage) {
        switch message {
        case .ready: isReady = true
        case .error: hasFailed = true
        default: break
        }
        onMessage?(message)
    }

    // MARK: Debug console

    #if DEBUG
    /// Debug builds only: page errors and console errors go to the app's log as `[Alma] page …`.
    private final class DebugConsoleHandler: NSObject, WKScriptMessageHandler {
        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
            Alma.log("page \(message.body)")
        }
    }

    private static func installDebugConsole(on configuration: WKWebViewConfiguration) {
        let source = """
        (function () {
          var post = function (kind, text) {
            try { window.webkit.messageHandlers.almaDebug.postMessage(kind + ": " + String(text).slice(0, 500)); } catch (e) {}
          };
          window.addEventListener("error", function (e) {
            post("error", (e.message || "") + " @ " + (e.filename || (e.target && (e.target.src || e.target.href)) || "") + ":" + (e.lineno || ""));
          }, true);
          window.addEventListener("unhandledrejection", function (e) { post("rejection", e.reason && (e.reason.stack || e.reason)); });
          var original = console.error;
          console.error = function () { post("console.error", Array.prototype.join.call(arguments, " ")); return original.apply(console, arguments); };
        })();
        """
        configuration.userContentController.addUserScript(
            WKUserScript(source: source, injectionTime: .atDocumentStart, forMainFrameOnly: true)
        )
        configuration.userContentController.add(DebugConsoleHandler(), name: "almaDebug")
    }
    #endif
}

/// Keeps the user content controller from retaining the page.
private final class ScriptMessageRelay: NSObject, WKScriptMessageHandler {
    weak var page: AlmaWebPage?

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        // Only the chat page itself talks to the app, not embedded frames.
        guard message.frameInfo.isMainFrame, let parsed = AlmaBridgeMessage.parse(message.body) else { return }
        DispatchQueue.main.async { [weak page] in page?.receive(parsed) }
    }
}

/// Failure watching while the page is not adopted. The controller replaces this delegate.
extension AlmaWebPage: WKNavigationDelegate {
    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction,
        decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
    ) {
        // Unadopted: never leave the chat page, and never open anything.
        guard let url = navigationAction.request.url, let client, let target = navigationAction.targetFrame,
              !target.isMainFrame || client.builder.isChatPage(url) else {
            decisionHandler(.cancel)
            return
        }
        decisionHandler(.allow)
    }

    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationResponse: WKNavigationResponse,
        decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void
    ) {
        if navigationResponse.isForMainFrame,
           let http = navigationResponse.response as? HTTPURLResponse, http.statusCode >= 400 {
            hasFailed = true
        }
        decisionHandler(.allow)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        noteFailure(error)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        noteFailure(error)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        hasFailed = true
    }

    private func noteFailure(_ error: Error) {
        let nsError = error as NSError
        if nsError.domain == NSURLErrorDomain, nsError.code == NSURLErrorCancelled { return }
        if nsError.domain == "WebKitErrorDomain", nsError.code == 102 { return }
        hasFailed = true
    }
}
#endif
