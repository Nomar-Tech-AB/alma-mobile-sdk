package se.nomar.alma.internal

import android.annotation.SuppressLint
import android.content.Context
import android.content.MutableContextWrapper
import android.net.Uri
import android.view.ViewGroup
import android.webkit.RenderProcessGoneDetail
import android.webkit.ValueCallback
import android.webkit.WebChromeClient
import android.webkit.WebResourceError
import android.webkit.WebResourceRequest
import android.webkit.WebResourceResponse
import android.webkit.WebView
import android.webkit.WebViewClient

/**
 * One chat page in a WebView, either loaded ahead of time (`Alma.preload`) or created by
 * [se.nomar.alma.AlmaChatActivity]. The WebView is built on a [MutableContextWrapper] around the
 * application context; the activity swaps its own context in when it adopts the session.
 *
 * Everything the page does (bridge messages, load errors, links, file choosers) goes to [listener]
 * while one is attached. Without a listener the session only records what it needs to decide later:
 * [ready] and [failureReason].
 */
internal class ChatSession private constructor(
    private val appContext: Context,
    private val wrapper: MutableContextWrapper,
    val webView: WebView,
    private val policy: UrlPolicy,
    override val key: AlmaRequest,
    override val startedAtMs: Long,
) : Preloaded {

    interface Listener {
        fun onBridgeMessage(message: BridgeMessage)
        fun onLoadError(reason: String)
        fun onRenderProcessGone()
        fun openExternal(url: String)
        fun onShowFileChooser(callback: ValueCallback<Array<Uri>>, params: WebChromeClient.FileChooserParams): Boolean
    }

    var listener: Listener? = null
        private set

    /** The page has posted `ready` since the last [load]. */
    var ready: Boolean = false
        private set

    var failureReason: String? = null
        private set

    private var renderGone = false
    private var destroyed = false

    override val healthy: Boolean get() = !destroyed && !renderGone && failureReason == null

    /** Always `loadUrl(url, headers)`: the headers only exist on that first request, never `reload()`. */
    fun load(request: AlmaRequest) {
        ready = false
        failureReason = null
        webView.loadUrl(request.url, request.headers)
    }

    /** Routes the page to [listener] and gives the WebView [context] (the activity) as its base context. */
    fun attach(context: Context, listener: Listener) {
        wrapper.baseContext = context
        this.listener = listener
    }

    override fun destroy() {
        if (destroyed) return
        destroyed = true
        listener = null
        wrapper.baseContext = appContext
        (webView.parent as? ViewGroup)?.removeView(webView)
        webView.removeJavascriptInterface(AlmaBridge.NAME)
        webView.destroy()
    }

    // Main thread (AlmaBridge posts there).
    private fun dispatch(message: BridgeMessage) {
        if (destroyed) return
        if (message == BridgeMessage.Ready) ready = true
        listener?.onBridgeMessage(message)
    }

    private inner class Client : WebViewClient() {
        override fun shouldOverrideUrlLoading(view: WebView, request: WebResourceRequest): Boolean {
            val url = request.url.toString()
            if (policy.isInApp(url)) return false
            if (request.isForMainFrame) listener?.openExternal(url)
            return true
        }

        override fun onReceivedError(view: WebView, request: WebResourceRequest, error: WebResourceError) {
            if (request.isForMainFrame) fail("${error.errorCode} ${error.description}")
        }

        override fun onReceivedHttpError(view: WebView, request: WebResourceRequest, errorResponse: WebResourceResponse) {
            // 4xx pages carry the localized message and post `error` themselves; only server failures get the native screen.
            if (request.isForMainFrame && errorResponse.statusCode >= 500) fail("http ${errorResponse.statusCode}")
        }

        override fun onRenderProcessGone(view: WebView, detail: RenderProcessGoneDetail): Boolean {
            renderGone = true
            listener?.onRenderProcessGone()
            return true
        }

        private fun fail(reason: String) {
            failureReason = reason
            listener?.onLoadError(reason)
        }
    }

    private inner class Chrome : WebChromeClient() {
        override fun onShowFileChooser(
            webView: WebView,
            filePathCallback: ValueCallback<Array<Uri>>,
            fileChooserParams: FileChooserParams,
        ): Boolean = listener?.onShowFileChooser(filePathCallback, fileChooserParams) ?: false
    }

    companion object {
        /** Must run on the main thread. */
        @SuppressLint("SetJavaScriptEnabled")
        fun create(appContext: Context, request: AlmaRequest, policy: UrlPolicy, nowMs: Long): ChatSession {
            val wrapper = MutableContextWrapper(appContext)
            val view = WebView(wrapper)
            val session = ChatSession(appContext, wrapper, view, policy, request, nowMs)
            view.apply {
                layoutParams = android.widget.FrameLayout.LayoutParams(
                    ViewGroup.LayoutParams.MATCH_PARENT,
                    ViewGroup.LayoutParams.MATCH_PARENT,
                )
                settings.javaScriptEnabled = true
                settings.domStorageEnabled = true
                settings.allowFileAccess = false
                settings.allowContentAccess = false
                settings.setSupportMultipleWindows(false)
                webViewClient = session.Client()
                webChromeClient = session.Chrome()
                addJavascriptInterface(AlmaBridge(session::dispatch), AlmaBridge.NAME)
            }
            return session
        }
    }
}
