package se.nomar.alma

import android.content.ActivityNotFoundException
import android.content.Intent
import android.content.pm.ApplicationInfo
import android.content.res.Configuration
import android.graphics.Color
import android.graphics.drawable.ColorDrawable
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.util.Log
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.webkit.ValueCallback
import android.webkit.WebChromeClient
import android.webkit.WebView
import android.widget.Button
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.TextView
import androidx.activity.ComponentActivity
import androidx.activity.OnBackPressedCallback
import androidx.activity.SystemBarStyle
import androidx.activity.enableEdgeToEdge
import androidx.activity.result.contract.ActivityResultContracts
import androidx.browser.customtabs.CustomTabsIntent
import androidx.core.view.ViewCompat
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import se.nomar.alma.internal.BridgeMessage
import se.nomar.alma.internal.ChatSession
import se.nomar.alma.internal.ExternalTarget
import se.nomar.alma.internal.SkeletonView
import se.nomar.alma.internal.UrlPolicy

/**
 * Full-screen host for Alma's web chat. Start it with [Alma.open], not directly.
 *
 * Rotation and other configuration changes are handled in place (see the manifest), so the page
 * is never reloaded by them. If [Alma.preload] has a matching page ready, it is adopted instead
 * of loading a new one.
 */
public class AlmaChatActivity : ComponentActivity() {

    private lateinit var theme: AlmaTheme
    private lateinit var root: FrameLayout
    private lateinit var skeleton: SkeletonView
    private lateinit var errorView: LinearLayout
    private var session: ChatSession? = null
    private val webView: WebView? get() = session?.webView

    private val listener = object : ChatSession.Listener {
        override fun onBridgeMessage(message: BridgeMessage) = handleBridgeMessage(message)
        override fun onLoadError(reason: String) = showError(reason)
        override fun onRenderProcessGone() {
            log("render process gone")
            recreate()
        }
        override fun openExternal(url: String) = this@AlmaChatActivity.openExternal(url)
        override fun onShowFileChooser(
            callback: ValueCallback<Array<Uri>>,
            params: WebChromeClient.FileChooserParams,
        ): Boolean = showFileChooser(callback, params)
    }

    private val main = Handler(Looper.getMainLooper())
    private val debug: Boolean get() = (applicationInfo.flags and ApplicationInfo.FLAG_DEBUGGABLE) != 0

    private var tokenReloads = 0
    private var fileCallback: ValueCallback<Array<Uri>>? = null

    private val readyTimeout = Runnable {
        if (session?.ready != true) showError("page did not post ready within ${READY_TIMEOUT_MS} ms")
    }

    private val fileChooser = registerForActivityResult(ActivityResultContracts.StartActivityForResult()) { result ->
        fileCallback?.onReceiveValue(WebChromeClient.FileChooserParams.parseResult(result.resultCode, result.data))
        fileCallback = null
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        theme = runCatching { AlmaTheme.valueOf(intent.getStringExtra(EXTRA_THEME) ?: "") }
            .getOrDefault(AlmaTheme.System)
        val dark = isDark()
        // Transparent bars with no scrim: the root background shows through, so the bars take the
        // page colour. The style is explicit because the default follows the device, not [theme].
        val transparent = Color.TRANSPARENT
        enableEdgeToEdge(
            statusBarStyle = if (dark) SystemBarStyle.dark(transparent) else SystemBarStyle.light(transparent, transparent),
            navigationBarStyle = if (dark) SystemBarStyle.dark(transparent) else SystemBarStyle.light(transparent, transparent),
        )
        if (Build.VERSION.SDK_INT >= 29) {
            window.isNavigationBarContrastEnforced = false // no grey scrim behind 3-button navigation
        }
        super.onCreate(savedInstanceState)
        window.setBackgroundDrawable(ColorDrawable(background(dark)))

        if (Alma.baseUrl == null) {
            // Process was restored without the app calling Alma.configure(...) again.
            finish()
            return
        }

        root = FrameLayout(this)
        skeleton = SkeletonView(this).apply {
            layoutParams = FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT)
            isClickable = true // swallow touches while the page is not shown
        }
        errorView = buildErrorView()
        root.addView(skeleton)
        root.addView(errorView)
        setContentView(root)

        // systemBars | ime reports the larger of the two per side, so with the keyboard open the
        // bottom inset is the keyboard height alone (it already covers the navigation bar): no gap.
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
                val view = webView
                if (errorView.visibility != View.VISIBLE && view != null && view.canGoBack()) view.goBack() else finish()
            }
        })

        if (debug) WebView.setWebContentsDebuggingEnabled(true)
        start()
    }

    override fun onConfigurationChanged(newConfig: Configuration) {
        super.onConfigurationChanged(newConfig)
        if (this::root.isInitialized) applyTheme()
    }

    override fun onDestroy() {
        main.removeCallbacks(readyTimeout)
        fileCallback?.onReceiveValue(null)
        fileCallback = null
        session?.destroy()
        session = null
        super.onDestroy()
    }

    // -- Loading ---------------------------------------------------------------------------------

    /** Adopts the preloaded page when there is a matching one, otherwise loads a fresh one. */
    private fun start() {
        val request = Alma.buildRequest(theme)
        val app = Alma.applicationContext
        val base = Alma.baseUrl
        if (request == null || app == null || base == null) {
            finish()
            return
        }
        val adopted = Alma.takePreloaded(request)
        val chat = adopted ?: try {
            ChatSession.create(app, request, UrlPolicy(base), Alma.nowMs())
        } catch (e: RuntimeException) {
            // No WebView provider on the device.
            showError("cannot create WebView: ${e.message}")
            return
        }
        session = chat
        val view = chat.webView
        view.alpha = 0f
        root.addView(view, 0)
        chat.attach(this, listener)
        log(if (adopted != null) "adopted preloaded page" else "loading fresh page")

        if (adopted == null) {
            chat.load(request)
        }
        if (chat.ready) {
            showReady(animate = false)
        } else {
            main.postDelayed(readyTimeout, READY_TIMEOUT_MS)
        }
    }

    /** Retry and token reload: always with headers, never `reload()`. */
    private fun reload() {
        val request = Alma.buildRequest(theme)
        val chat = session
        if (request == null || chat == null) {
            finish()
            return
        }
        errorView.visibility = View.GONE
        skeleton.alpha = 1f
        skeleton.visibility = View.VISIBLE
        chat.webView.alpha = 0f
        chat.load(request)
        main.removeCallbacks(readyTimeout)
        main.postDelayed(readyTimeout, READY_TIMEOUT_MS)
    }

    private fun showReady(animate: Boolean) {
        val view = webView ?: return
        main.removeCallbacks(readyTimeout)
        errorView.visibility = View.GONE
        if (!animate) {
            view.alpha = 1f
            skeleton.visibility = View.GONE
            return
        }
        view.animate().alpha(1f).setDuration(FADE_MS).start()
        skeleton.animate().alpha(0f).setDuration(FADE_MS).withEndAction {
            skeleton.visibility = View.GONE
        }.start()
    }

    private fun showError(reason: String) {
        if (isFinishing || isDestroyed) return
        log("load failed: $reason")
        main.removeCallbacks(readyTimeout)
        skeleton.animate().cancel()
        skeleton.visibility = View.GONE
        webView?.let { it.animate().cancel(); it.alpha = 0f }
        errorView.visibility = View.VISIBLE
    }

    // -- Page callbacks ------------------------------------------------------------------------

    private fun handleBridgeMessage(message: BridgeMessage) {
        if (isFinishing || isDestroyed) return
        when (message) {
            BridgeMessage.Ready -> {
                tokenReloads = 0
                showReady(animate = true)
            }
            BridgeMessage.Close -> finish()
            is BridgeMessage.OpenUrl -> openExternal(message.url)
            is BridgeMessage.Error -> {
                if (message.isTokenExpired) {
                    // Guard against a reload loop if the server keeps answering token_expired.
                    if (tokenReloads++ < MAX_TOKEN_RELOADS) reload() else showError("token_expired persisted")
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

    private fun showFileChooser(
        callback: ValueCallback<Array<Uri>>,
        params: WebChromeClient.FileChooserParams,
    ): Boolean {
        fileCallback?.onReceiveValue(null)
        fileCallback = callback
        return try {
            fileChooser.launch(params.createIntent())
            true
        } catch (_: ActivityNotFoundException) {
            fileCallback = null
            callback.onReceiveValue(null)
            false
        }
    }

    // -- Native chrome ---------------------------------------------------------------------------

    private fun isDark(): Boolean = when (theme) {
        AlmaTheme.Dark -> true
        AlmaTheme.Light -> false
        AlmaTheme.System ->
            (resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK) == Configuration.UI_MODE_NIGHT_YES
    }

    private fun background(dark: Boolean) = if (dark) Color.rgb(0x11, 0x11, 0x11) else Color.WHITE

    private fun applyTheme() {
        val dark = isDark()
        val foreground = if (dark) Color.WHITE else Color.BLACK
        root.setBackgroundColor(background(dark))
        errorView.setBackgroundColor(background(dark))
        skeleton.dark = dark
        for (i in 0 until errorView.childCount) (errorView.getChildAt(i) as? TextView)?.setTextColor(foreground)
        window.setBackgroundDrawable(ColorDrawable(background(dark)))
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
            visibility = View.GONE
            layoutParams = FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT)
            isClickable = true // swallow touches meant for the WebView underneath
            addView(text(R.string.alma_error_title, 18f, true))
            addView(text(R.string.alma_error_message, 14f, false))
            addView(Button(this@AlmaChatActivity).apply {
                setText(R.string.alma_retry)
                setOnClickListener { reload() }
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
        private const val READY_TIMEOUT_MS = 20_000L
        private const val FADE_MS = 200L
        private const val MAX_TOKEN_RELOADS = 2
    }
}
