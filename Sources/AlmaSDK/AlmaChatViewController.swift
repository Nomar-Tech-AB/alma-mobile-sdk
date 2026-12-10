#if canImport(UIKit) && canImport(WebKit)
import UIKit
import WebKit

/// Full-screen host for the chat page. Everything visible is the page itself; the native
/// parts are the loading skeleton and an error state with retry and close.
final class AlmaChatViewController: UIViewController {
    /// How long the page has to post `ready` before the native error state appears. The
    /// skeleton makes a long wait acceptable; a cold simulator needed more than 10 s.
    static let readyTimeout: TimeInterval = 20

    var onClose: (() -> Void)?

    private let client: AlmaClient?
    private let theme: AlmaTheme
    private let page: AlmaWebPage
    /// The page came from `Alma.preload()` and has not been loaded again by this controller.
    private var usesPreloadedLoad: Bool
    private var webView: WKWebView { page.webView }
    private let skeleton = AlmaSkeletonView()
    private let errorView = UIView()
    private let errorLabel = UILabel()
    private var readyTimeoutItem: DispatchWorkItem?
    private var lastTokenReload: Date?
    private var isReady = false
    private var webViewBottom: NSLayoutConstraint!
    private var keyboardVisible = false
    /// Background colour read from the page after `ready`; `nil` until then.
    private var pageBackground: UIColor?

    init(client: AlmaClient?, theme: AlmaTheme = .system) {
        self.client = client
        self.theme = theme
        if let client, let preloaded = AlmaPreloader.shared.take(client: client, theme: theme) {
            page = preloaded
            usesPreloadedLoad = true
        } else {
            page = AlmaWebPage(client: client)
            usesPreloadedLoad = false
        }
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
        page.invalidate()
    }

    // MARK: Lifecycle

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = AlmaPalette.pageBackground
        setUpWebView()
        setUpSkeleton()
        setUpErrorView()
        NotificationCenter.default.addObserver(
            self, selector: #selector(keyboardWillChange(_:)),
            name: UIResponder.keyboardWillChangeFrameNotification, object: nil
        )
        if usesPreloadedLoad, !page.hasFailed {
            resumePreloaded()
        } else {
            load()
        }
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        // The page may have switched between light and dark (theme=system): read it again.
        if isReady, previousTraitCollection?.userInterfaceStyle != traitCollection.userInterfaceStyle {
            pageBackground = nil
            applyBackground(AlmaPalette.pageBackground)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in self?.samplePageBackground() }
        }
    }

    @objc private func keyboardWillChange(_ notification: Notification) {
        guard let frame = (notification.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? NSValue)?.cgRectValue
        else { return }
        let overlap = max(0, view.convert(view.bounds, to: nil).intersection(frame).height)
        let duration = (notification.userInfo?[UIResponder.keyboardAnimationDurationUserInfoKey] as? Double) ?? 0.25
        keyboardVisible = overlap > 0
        webViewBottom.constant = -overlap
        // The keyboard sits where the home indicator area is, so the web view must not also
        // keep a bottom safe-area inset while the keyboard is up (see `cancelBottomSafeAreaIfNeeded`).
        if !keyboardVisible { additionalSafeAreaInsets.bottom = 0 }
        UIView.animate(withDuration: duration, animations: {
            self.view.layoutIfNeeded()
        }, completion: { _ in
            self.cancelBottomSafeAreaIfNeeded()
        })
    }

    /// With the keyboard up, the web view's bottom edge is the keyboard's top edge, so it
    /// should report no bottom safe-area inset. If UIKit still reports one (the page would
    /// then pad the input by the home indicator height, a gap of about 34 pt), cancel it.
    /// Measured after layout, so it never feeds back on itself.
    private func cancelBottomSafeAreaIfNeeded() {
        guard keyboardVisible else { return }
        view.layoutIfNeeded()
        let remaining = webView.safeAreaInsets.bottom
        guard remaining > 0.5 else { return }
        Alma.log("web view kept a bottom safe-area inset of \(remaining) pt with the keyboard up; cancelling it")
        additionalSafeAreaInsets.bottom -= remaining
        view.layoutIfNeeded()
    }

    private func setUpWebView() {
        let webView = self.webView
        webView.translatesAutoresizingMaskIntoConstraints = false
        webView.navigationDelegate = self
        webView.uiDelegate = self
        page.onMessage = { [weak self] message in self?.handle(message) }
        view.addSubview(webView)
        // Edge to edge; the bottom is raised by the keyboard height so the input stays visible.
        webViewBottom = webView.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        NSLayoutConstraint.activate([
            webView.topAnchor.constraint(equalTo: view.topAnchor),
            webView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            webView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            webViewBottom
        ])
    }

    private func setUpSkeleton() {
        skeleton.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(skeleton)
        NSLayoutConstraint.activate([
            skeleton.topAnchor.constraint(equalTo: view.topAnchor),
            skeleton.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            skeleton.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            skeleton.trailingAnchor.constraint(equalTo: view.trailingAnchor)
        ])
    }

    private func setUpErrorView() {
        errorView.translatesAutoresizingMaskIntoConstraints = false
        errorView.backgroundColor = AlmaPalette.pageBackground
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
        usesPreloadedLoad = false
        errorView.isHidden = true
        isReady = false
        showSkeleton()
        guard let request = client?.makeRequest(theme: theme) else {
            showError(Self.localized("Support chat is not set up.", sv: "Supportchatten är inte konfigurerad."))
            return
        }
        page.load(request)
        startReadyTimer()
    }

    /// Continues with a page that was loaded in the background: shows it at once if it
    /// has already said `ready`, otherwise waits for `ready` like a normal load.
    private func resumePreloaded() {
        if page.isReady {
            didBecomeReady(animated: false)
        } else {
            showSkeleton()
            startReadyTimer()
        }
    }

    private func showSkeleton() {
        skeleton.layer.removeAllAnimations()
        skeleton.alpha = 1
        skeleton.isHidden = false
        skeleton.startAnimating()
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
        skeleton.stopAnimating()
        skeleton.isHidden = true
        errorLabel.text = message
            ?? Self.localized("Couldn't load the chat.", sv: "Det gick inte att ladda chatten.")
        errorView.isHidden = false
    }

    private func didBecomeReady(animated: Bool = true) {
        isReady = true
        readyTimeoutItem?.cancel()
        errorView.isHidden = true
        samplePageBackground()
        guard animated, !skeleton.isHidden else {
            skeleton.stopAnimating()
            skeleton.isHidden = true
            return
        }
        UIView.animate(withDuration: 0.25, delay: 0, options: [.curveEaseOut, .beginFromCurrentState], animations: {
            self.skeleton.alpha = 0
        }, completion: { _ in
            // `load()` may have shown the skeleton again in the meantime.
            guard self.isReady else { return }
            self.skeleton.stopAnimating()
            self.skeleton.isHidden = true
        })
    }

    // MARK: Background

    /// Makes the native background match the page, so no band shows under the status bar
    /// or around the keyboard. The page's own panel colour (the widget's theme) is read from
    /// the element in the middle of the screen; the default white / near-black is the fallback.
    private func samplePageBackground() {
        let script = """
        (function () {
          var el = document.elementFromPoint(Math.floor(innerWidth / 2), Math.floor(innerHeight / 2));
          while (el) {
            var c = getComputedStyle(el).backgroundColor;
            if (c && c !== "transparent" && !/^rgba\\(.*,\\s*0\\)$/.test(c)) return c;
            el = el.parentElement;
          }
          return null;
        })()
        """
        webView.evaluateJavaScript(script) { [weak self] result, _ in
            guard let self, let css = result as? String, let color = Self.parseCSSColor(css) else { return }
            self.pageBackground = color
            self.applyBackground(color)
        }
    }

    private func applyBackground(_ color: UIColor) {
        view.backgroundColor = color
        skeleton.backgroundColor = color
        errorView.backgroundColor = color
        webView.underPageBackgroundColor = color
    }

    /// Parses `rgb(r, g, b)`, `rgba(r, g, b, a)` and `color(srgb r g b / a)`; fully
    /// opaque colours only.
    static func parseCSSColor(_ css: String) -> UIColor? {
        let numbers = css.split(whereSeparator: { !"0123456789.-".contains($0) }).compactMap { Double($0) }
        guard numbers.count >= 3 else { return nil }
        let isSRGB = css.hasPrefix("color(")
        let scale: Double = isSRGB ? 1 : 255
        let alpha = numbers.count >= 4 ? numbers[3] : 1
        guard alpha >= 0.99 else { return nil }
        func clamp(_ value: Double) -> CGFloat { CGFloat(min(max(value / scale, 0), 1)) }
        return UIColor(red: clamp(numbers[0]), green: clamp(numbers[1]), blue: clamp(numbers[2]), alpha: 1)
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
