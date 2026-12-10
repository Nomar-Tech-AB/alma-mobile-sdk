#if canImport(UIKit) && canImport(WebKit)
import UIKit
import WebKit

/// Full-screen host for the chat page. Everything visible is the page itself; the native
/// parts are the loading indicator and an error state with retry and close.
final class AlmaChatViewController: UIViewController {
    /// How long the page has to post `ready` before the native error state appears.
    static let readyTimeout: TimeInterval = 10

    var onClose: (() -> Void)?

    private let client: AlmaClient?
    private let theme: AlmaTheme
    private var webView: WKWebView!
    private let spinner = UIActivityIndicatorView(style: .large)
    private let errorView = UIView()
    private let errorLabel = UILabel()
    private var readyTimeoutItem: DispatchWorkItem?
    private var lastTokenReload: Date?
    private var isReady = false
    private var webViewBottom: NSLayoutConstraint!

    init(client: AlmaClient?, theme: AlmaTheme = .system) {
        self.client = client
        self.theme = theme
        super.init(nibName: nil, bundle: nil)
        switch theme {
        case .light: overrideUserInterfaceStyle = .light
        case .dark: overrideUserInterfaceStyle = .dark
        case .system: break
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    deinit {
        readyTimeoutItem?.cancel()
        webView?.configuration.userContentController.removeScriptMessageHandler(
            forName: AlmaBridgeMessage.handlerName
        )
    }

    // MARK: Lifecycle

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        setUpWebView()
        setUpSpinner()
        setUpErrorView()
        NotificationCenter.default.addObserver(
            self, selector: #selector(keyboardWillChange(_:)),
            name: UIResponder.keyboardWillChangeFrameNotification, object: nil
        )
        load()
    }

    @objc private func keyboardWillChange(_ notification: Notification) {
        guard let frame = (notification.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? NSValue)?.cgRectValue
        else { return }
        let overlap = max(0, view.convert(view.bounds, to: nil).intersection(frame).height)
        let duration = (notification.userInfo?[UIResponder.keyboardAnimationDurationUserInfoKey] as? Double) ?? 0.25
        webViewBottom.constant = -overlap
        UIView.animate(withDuration: duration) { self.view.layoutIfNeeded() }
    }

    private func setUpWebView() {
        let configuration = WKWebViewConfiguration()
        configuration.allowsInlineMediaPlayback = true
        configuration.dataDetectorTypes = []
        configuration.userContentController.add(
            WeakScriptMessageHandler(self), name: AlmaBridgeMessage.handlerName
        )
        #if DEBUG
        installDebugConsole(on: configuration)
        #endif

        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.translatesAutoresizingMaskIntoConstraints = false
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.isOpaque = false
        webView.backgroundColor = .clear
        webView.scrollView.backgroundColor = .clear
        // The page handles safe areas itself (viewport-fit=cover, env(safe-area-inset-*)).
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.scrollView.alwaysBounceHorizontal = false
        webView.scrollView.showsHorizontalScrollIndicator = false
        #if DEBUG
        if #available(iOS 16.4, *) { webView.isInspectable = true }
        #endif
        view.addSubview(webView)
        // Edge to edge; the bottom is raised by the keyboard height so the input stays visible.
        webViewBottom = webView.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        NSLayoutConstraint.activate([
            webView.topAnchor.constraint(equalTo: view.topAnchor),
            webView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            webView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            webViewBottom
        ])
        self.webView = webView
    }

    private func setUpSpinner() {
        spinner.translatesAutoresizingMaskIntoConstraints = false
        spinner.hidesWhenStopped = true
        view.addSubview(spinner)
        NSLayoutConstraint.activate([
            spinner.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            spinner.centerYAnchor.constraint(equalTo: view.centerYAnchor)
        ])
    }

    private func setUpErrorView() {
        errorView.translatesAutoresizingMaskIntoConstraints = false
        errorView.backgroundColor = .systemBackground
        errorView.isHidden = true

        errorLabel.font = .preferredFont(forTextStyle: .body)
        errorLabel.textColor = .label
        errorLabel.textAlignment = .center
        errorLabel.numberOfLines = 0
        errorLabel.adjustsFontForContentSizeCategory = true

        var retryConfiguration = UIButton.Configuration.filled()
        retryConfiguration.title = Self.localized("Try again", sv: "Försök igen")
        let retry = UIButton(configuration: retryConfiguration, primaryAction: UIAction { [weak self] _ in
            self?.load()
        })

        var closeConfiguration = UIButton.Configuration.plain()
        closeConfiguration.title = Self.localized("Close", sv: "Stäng")
        let close = UIButton(configuration: closeConfiguration, primaryAction: UIAction { [weak self] _ in
            self?.close()
        })

        let stack = UIStackView(arrangedSubviews: [errorLabel, retry, close])
        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.axis = .vertical
        stack.spacing = 12
        stack.alignment = .fill
        errorView.addSubview(stack)
        view.addSubview(errorView)
        NSLayoutConstraint.activate([
            errorView.topAnchor.constraint(equalTo: view.topAnchor),
            errorView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            errorView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            errorView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            stack.centerYAnchor.constraint(equalTo: errorView.centerYAnchor),
            stack.leadingAnchor.constraint(equalTo: errorView.safeAreaLayoutGuide.leadingAnchor, constant: 32),
            stack.trailingAnchor.constraint(equalTo: errorView.safeAreaLayoutGuide.trailingAnchor, constant: -32)
        ])
    }

    // MARK: Loading

    /// Loads the page with its headers. Used for the first load, retry, and `token_expired`;
    /// `reload()` is never used because it would drop the headers.
    private func load() {
        errorView.isHidden = true
        isReady = false
        spinner.startAnimating()
        guard let request = client?.makeRequest(theme: theme) else {
            showError(Self.localized("Support chat is not set up.", sv: "Supportchatten är inte konfigurerad."))
            return
        }
        webView.load(request)
        startReadyTimer()
    }

    private func startReadyTimer() {
        readyTimeoutItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            guard let self, !self.isReady else { return }
            self.showError()
        }
        readyTimeoutItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.readyTimeout, execute: item)
    }

    private func showError(_ message: String? = nil) {
        readyTimeoutItem?.cancel()
        spinner.stopAnimating()
        errorLabel.text = message
            ?? Self.localized("Couldn't load the chat.", sv: "Det gick inte att ladda chatten.")
        errorView.isHidden = false
    }

    private func didBecomeReady() {
        isReady = true
        readyTimeoutItem?.cancel()
        spinner.stopAnimating()
        errorView.isHidden = true
    }

    private func close() {
        if let onClose {
            onClose()
        } else if presentingViewController != nil {
            dismiss(animated: true)
        }
    }

    private func openExternally(_ url: URL) {
        guard AlmaURLPolicy.canOpenExternally(url) else {
            Alma.log("blocked external url with scheme \(url.scheme ?? "nil")")
            return
        }
        UIApplication.shared.open(url)
    }

    // MARK: Bridge

    fileprivate func handle(_ message: AlmaBridgeMessage) {
        switch message {
        case .ready:
            didBecomeReady()
        case .close:
            close()
        case .openURL(let url):
            openExternally(url)
        case .error(.tokenExpired):
            // Guard against a reload loop if the server keeps answering token_expired.
            if let last = lastTokenReload, Date().timeIntervalSince(last) < 5 { return }
            lastTokenReload = Date()
            load()
        case .error(let error):
            Alma.log("page error: \(error)")
        }
    }

    private static func localized(_ en: String, sv: String) -> String {
        Locale.preferredLanguages.first?.hasPrefix("sv") == true ? sv : en
    }
}

// MARK: - Debug console

#if DEBUG
/// Debug builds only: page errors and console errors go to the app's log as `[Alma] page …`.
private final class DebugConsoleHandler: NSObject, WKScriptMessageHandler {
    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        Alma.log("page \(message.body)")
    }
}

extension AlmaChatViewController {
    fileprivate func installDebugConsole(on configuration: WKWebViewConfiguration) {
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
}
#endif

// MARK: - Script messages

/// Keeps the user content controller from retaining the view controller.
private final class WeakScriptMessageHandler: NSObject, WKScriptMessageHandler {
    private weak var target: AlmaChatViewController?

    init(_ target: AlmaChatViewController) {
        self.target = target
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        // Only the chat page itself talks to the app, not embedded frames.
        guard message.frameInfo.isMainFrame, let parsed = AlmaBridgeMessage.parse(message.body) else { return }
        DispatchQueue.main.async { [weak target] in target?.handle(parsed) }
    }
}

// MARK: - Navigation

extension AlmaChatViewController: WKNavigationDelegate {
    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction,
        decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
    ) {
        guard let url = navigationAction.request.url, let client else {
            decisionHandler(.cancel)
            return
        }
        // target=_blank / window.open: no target frame. Never inside the web view.
        guard let target = navigationAction.targetFrame else {
            openExternally(url)
            decisionHandler(.cancel)
            return
        }
        // Embedded frames (media, previews) may navigate; only the main frame is pinned to /m/.
        if !target.isMainFrame {
            decisionHandler(.allow)
            return
        }
        if client.builder.isChatPage(url) {
            decisionHandler(.allow)
        } else {
            openExternally(url)
            decisionHandler(.cancel)
        }
    }

    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationResponse: WKNavigationResponse,
        decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void
    ) {
        if navigationResponse.isForMainFrame,
           let http = navigationResponse.response as? HTTPURLResponse, http.statusCode >= 400 {
            showError()
        }
        decisionHandler(.allow)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        handleFailure(error)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        handleFailure(error)
    }

    private func handleFailure(_ error: Error) {
        let nsError = error as NSError
        // Cancelled navigations (ones we refused above) are not failures.
        if nsError.domain == NSURLErrorDomain, nsError.code == NSURLErrorCancelled { return }
        if nsError.domain == "WebKitErrorDomain", nsError.code == 102 { return }
        Alma.log("load failed: \(nsError.domain) \(nsError.code)")
        showError()
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        load()
    }
}

// MARK: - UI delegate

extension AlmaChatViewController: WKUIDelegate {
    func webView(
        _ webView: WKWebView,
        createWebViewWith configuration: WKWebViewConfiguration,
        for navigationAction: WKNavigationAction,
        windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        if let url = navigationAction.request.url { openExternally(url) }
        return nil
    }

    func webView(
        _ webView: WKWebView,
        runJavaScriptAlertPanelWithMessage message: String,
        initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping () -> Void
    ) {
        let alert = UIAlertController(title: nil, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .default) { _ in completionHandler() })
        present(alert, animated: true)
    }

    func webView(
        _ webView: WKWebView,
        runJavaScriptConfirmPanelWithMessage message: String,
        initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping (Bool) -> Void
    ) {
        let alert = UIAlertController(title: nil, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: Self.localized("Cancel", sv: "Avbryt"), style: .cancel) { _ in
            completionHandler(false)
        })
        alert.addAction(UIAlertAction(title: "OK", style: .default) { _ in completionHandler(true) })
        present(alert, animated: true)
    }
}
#endif
