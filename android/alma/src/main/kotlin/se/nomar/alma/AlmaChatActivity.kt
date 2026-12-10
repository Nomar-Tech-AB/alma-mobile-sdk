package se.nomar.alma

import android.annotation.SuppressLint
import android.content.ActivityNotFoundException
import android.content.Intent
import android.content.pm.ApplicationInfo
import android.content.res.Configuration
import android.graphics.Color
import android.net.Uri
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.util.Log
import android.view.Gravity
import android.view.ViewGroup
import android.webkit.ValueCallback
import android.webkit.WebChromeClient
import android.webkit.WebResourceError
import android.webkit.WebResourceRequest
import android.webkit.WebResourceResponse
import android.webkit.WebView
import android.webkit.WebViewClient
import android.webkit.RenderProcessGoneDetail
import android.widget.Button
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.ProgressBar
import android.widget.TextView
import androidx.activity.ComponentActivity
import androidx.activity.OnBackPressedCallback
import androidx.activity.enableEdgeToEdge
import androidx.activity.result.contract.ActivityResultContracts
import androidx.browser.customtabs.CustomTabsIntent
import androidx.core.view.ViewCompat
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import se.nomar.alma.internal.AlmaBridge
import se.nomar.alma.internal.BridgeMessage
import se.nomar.alma.internal.ExternalTarget
import se.nomar.alma.internal.UrlPolicy

/**
 * Full-screen host for Alma's web chat. Start it with [Alma.open], not directly.
 *
 * Rotation and other configuration changes are handled in place (see the manifest), so the page
 * is never reloaded by them.
 */
public class AlmaChatActivity : ComponentActivity() {

    private lateinit var theme: AlmaTheme
    private lateinit var policy: UrlPolicy
    private lateinit var root: FrameLayout
    private lateinit var webView: WebView
    private lateinit var progress: ProgressBar
    private lateinit var errorView: LinearLayout

    private val main = Handler(Looper.getMainLooper())
    private val debug: Boolean get() = (applicationInfo.flags and ApplicationInfo.FLAG_DEBUGGABLE) != 0

    private var ready = false
    private var tokenReloads = 0
    private var fileCallback: ValueCallback<Array<Uri>>? = null

    private val readyTimeout = Runnable {
        if (!ready) showError("page did not post ready within ${READY_TIMEOUT_MS} ms")
    }

    private val fileChooser = registerForActivityResult(ActivityResultContracts.StartActivityForResult()) { result ->
        fileCallback?.onReceiveValue(WebChromeClient.FileChooserParams.parseResult(result.resultCode, result.data))
        fileCallback = null
    }

    @SuppressLint("SetJavaScriptEnabled")
    override fun onCreate(savedInstanceState: Bundle?) {
        enableEdgeToEdge()
        super.onCreate(savedInstanceState)

        val base = Alma.baseUrl
        if (base == null) {
            // Process was restored without the app calling Alma.configure(...) again.
            finish()
            return
        }
        policy = UrlPolicy(base)
        theme = runCatching { AlmaTheme.valueOf(intent.getStringExtra(EXTRA_THEME) ?: "") }
            .getOrDefault(AlmaTheme.System)

        root = FrameLayout(this)
        webView = WebView(this).apply {
            layoutParams = FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT)
            settings.javaScriptEnabled = true
            settings.domStorageEnabled = true
            settings.allowFileAccess = false
            settings.allowContentAccess = false
            settings.setSupportMultipleWindows(false)
            webViewClient = ChatWebViewClient()
            webChromeClient = ChatChromeClient()
            addJavascriptInterface(AlmaBridge(::onBridgeMessage), AlmaBridge.NAME)
        }
        if (debug) WebView.setWebContentsDebuggingEnabled(true)

        progress = ProgressBar(this).apply {
            isIndeterminate = true
            layoutParams = FrameLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT, Gravity.CENTER)
        }
        errorView = buildErrorView()

        root.addView(webView)
        root.addView(progress)
        root.addView(errorView)
        setContentView(root)

        ViewCompat.setOnApplyWindowInsetsListener(root) { view, insets ->
            val bars = insets.getInsets(
                WindowInsetsCompat.Type.systemBars() or WindowInsetsCompat.Type.displayCutout() or WindowInsetsCompat.Type.ime(),
            )
            view.setPadding(bars.left, bars.top, bars.right, bars.bottom)
            WindowInsetsCompat.CONSUMED
        }
        applyTheme()

        onBackPressedDispatcher.addCallback(this, object : OnBackPressedCallback(true) {
            override fun handleOnBackPressed() {
                if (errorView.visibility != android.view.View.VISIBLE && webView.canGoBack()) webView.goBack() else finish()
            }
        })

        load()
    }

    override fun onConfigurationChanged(newConfig: Configuration) {
        super.onConfigurationChanged(newConfig)
        applyTheme()
    }

    override fun onDestroy() {
        main.removeCallbacks(readyTimeout)
        fileCallback?.onReceiveValue(null)
        fileCallback = null
        if (this::webView.isInitialized) {
            (webView.parent as? ViewGroup)?.removeView(webView)
            webView.removeJavascriptInterface(AlmaBridge.NAME)
            webView.destroy()
        }
        super.onDestroy()
    }

    // -- Loading ---------------------------------------------------------------------------------

    /** Always `loadUrl(url, headers)`: the headers only exist on that first request, so never `reload()`. */
    private fun load() {
        val request = Alma.buildRequest(theme)
        if (request == null) {
            finish()
            return
        }
        ready = false
        errorView.visibility = android.view.View.GONE
        progress.visibility = android.view.View.VISIBLE
        webView.visibility = android.view.View.VISIBLE
        webView.loadUrl(request.url, request.headers)
        main.removeCallbacks(readyTimeout)
        main.postDelayed(readyTimeout, READY_TIMEOUT_MS)
    }

    private fun showError(reason: String) {
        if (isFinishing || isDestroyed) return
        log("load failed: $reason")
        main.removeCallbacks(readyTimeout)
        progress.visibility = android.view.View.GONE
        errorView.visibility = android.view.View.VISIBLE
    }

    // -- Bridge ----------------------------------------------------------------------------------

    private fun onBridgeMessage(message: BridgeMessage) {
        if (isFinishing || isDestroyed) return
        when (message) {
            BridgeMessage.Ready -> {
                ready = true
                tokenReloads = 0
                main.removeCallbacks(readyTimeout)
                progress.visibility = android.view.View.GONE
            }
            BridgeMessage.Close -> finish()
            is BridgeMessage.OpenUrl -> openExternal(message.url)
            is BridgeMessage.Error -> {
                if (message.isTokenExpired) {
                    // Guard against a reload loop if the server keeps answering token_expired.
                    if (tokenReloads++ < MAX_TOKEN_RELOADS) load() else showError("token_expired persisted")
                } else {
                    log("page error: ${message.code}")
                }
            }
        }
    }

    private fun openExternal(url: String) {
        try {
            when (UrlPolicy.classifyExternal(url)) {
                ExternalTarget.Browser -> try {
                    CustomTabsIntent.Builder().build().launchUrl(this, Uri.parse(url))
                } catch (_: ActivityNotFoundException) {
                    startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(url)))
                }
                ExternalTarget.Mail -> startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(url)))
                ExternalTarget.Phone -> startActivity(Intent(Intent.ACTION_DIAL, Uri.parse(url)))
                ExternalTarget.Blocked -> log("blocked url scheme")
            }
        } catch (_: ActivityNotFoundException) {
            log("no app to open the url")
        }
    }

    // -- WebView ---------------------------------------------------------------------------------

    private inner class ChatWebViewClient : WebViewClient() {
        override fun shouldOverrideUrlLoading(view: WebView, request: WebResourceRequest): Boolean {
            val url = request.url.toString()
            if (policy.isInApp(url)) return false
            if (request.isForMainFrame) openExternal(url)
            return true
        }

        override fun onReceivedError(view: WebView, request: WebResourceRequest, error: WebResourceError) {
            if (request.isForMainFrame) showError("${error.errorCode} ${error.description}")
        }

        override fun onReceivedHttpError(view: WebView, request: WebResourceRequest, errorResponse: WebResourceResponse) {
            // 4xx pages carry the localized message and post `error` themselves; only server failures get the native screen.
            if (request.isForMainFrame && errorResponse.statusCode >= 500) showError("http ${errorResponse.statusCode}")
        }

        override fun onRenderProcessGone(view: WebView, detail: RenderProcessGoneDetail): Boolean {
            log("render process gone")
            recreate()
            return true
        }
    }

    private inner class ChatChromeClient : WebChromeClient() {
        override fun onShowFileChooser(
            webView: WebView,
            filePathCallback: ValueCallback<Array<Uri>>,
            fileChooserParams: FileChooserParams,
        ): Boolean {
            fileCallback?.onReceiveValue(null)
            fileCallback = filePathCallback
            return try {
                fileChooser.launch(fileChooserParams.createIntent())
                true
            } catch (_: ActivityNotFoundException) {
                fileCallback = null
                filePathCallback.onReceiveValue(null)
                false
            }
        }
    }

    // -- Native chrome ---------------------------------------------------------------------------

    private fun applyTheme() {
        val dark = when (theme) {
            AlmaTheme.Dark -> true
            AlmaTheme.Light -> false
            AlmaTheme.System ->
                (resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK) == Configuration.UI_MODE_NIGHT_YES
        }
        val background = if (dark) Color.rgb(0x11, 0x11, 0x11) else Color.WHITE
        val foreground = if (dark) Color.WHITE else Color.BLACK
        root.setBackgroundColor(background)
        for (i in 0 until errorView.childCount) (errorView.getChildAt(i) as? TextView)?.setTextColor(foreground)
        WindowCompat.getInsetsController(window, root).apply {
            isAppearanceLightStatusBars = !dark
            isAppearanceLightNavigationBars = !dark
        }
    }

    private fun buildErrorView(): LinearLayout {
        val pad = (24 * resources.displayMetrics.density).toInt()
        fun text(res: Int, sizeSp: Float, bold: Boolean) = TextView(this).apply {
            setText(res)
            textSize = sizeSp
            gravity = Gravity.CENTER
            if (bold) setTypeface(typeface, android.graphics.Typeface.BOLD)
        }
        return LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER
            setPadding(pad, pad, pad, pad)
            visibility = android.view.View.GONE
            layoutParams = FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT)
            isClickable = true // swallow touches meant for the WebView underneath
            addView(text(R.string.alma_error_title, 18f, true))
            addView(text(R.string.alma_error_message, 14f, false))
            addView(Button(this@AlmaChatActivity).apply {
                setText(R.string.alma_retry)
                setOnClickListener { load() }
            })
            addView(Button(this@AlmaChatActivity).apply {
                setText(R.string.alma_close)
                setOnClickListener { finish() }
            })
        }
    }

    private fun log(message: String) {
        if (debug) Log.d(TAG, message)
    }

    internal companion object {
        const val EXTRA_THEME = "se.nomar.alma.theme"
        private const val TAG = "Alma"
        private const val READY_TIMEOUT_MS = 10_000L
        private const val MAX_TOKEN_RELOADS = 2
    }
}
