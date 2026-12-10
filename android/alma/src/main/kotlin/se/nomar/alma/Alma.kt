package se.nomar.alma

import android.content.ComponentCallbacks2
import android.content.Context
import android.content.Intent
import android.content.res.Configuration
import android.os.Handler
import android.os.Looper
import se.nomar.alma.internal.AlmaConfig
import se.nomar.alma.internal.AlmaRequest
import se.nomar.alma.internal.AlmaRequestBuilder
import se.nomar.alma.internal.AlmaUser
import se.nomar.alma.internal.ChatSession
import se.nomar.alma.internal.DEFAULT_BASE_URL
import se.nomar.alma.internal.PreloadPolicy
import se.nomar.alma.internal.PreloadSlot
import se.nomar.alma.internal.UrlPolicy
import se.nomar.alma.internal.VisitorId

/**
 * Alma, Nomar's AI support chat, as a full-screen screen in your app.
 *
 * ```
 * Alma.configure(applicationContext, publicId = "...", appKey = "alma_app_...")
 * Alma.preload(applicationContext)                          // optional: makes open() instant
 * Alma.setUser(name = "Anna", email = "anna@example.com")   // optional
 * Alma.open(activity)
 * ```
 */
public object Alma {
    private const val PREFS = "se.nomar.alma"
    private const val KEY_VISITOR = "visitor_id"

    private val lock = Any()
    private var appContext: Context? = null
    private var config: AlmaConfig? = null
    private var user: AlmaUser? = null
    private var visitorId: String? = null

    // Main thread only.
    private val preloaded = PreloadSlot<ChatSession>()
    private var callbacksRegistered = false
    private val mainHandler = Handler(Looper.getMainLooper())

    /** Call once, at app start. */
    @JvmStatic
    @JvmOverloads
    public fun configure(
        context: Context,
        publicId: String,
        appKey: String,
        baseUrl: String = DEFAULT_BASE_URL,
    ) {
        require(publicId.isNotBlank()) { "publicId is empty" }
        require(appKey.isNotBlank()) { "appKey is empty" }
        synchronized(lock) {
            appContext = context.applicationContext
            config = AlmaConfig(publicId.trim(), appKey.trim(), baseUrl.trim())
        }
        discardPreloaded()
    }

    /** Optional, any time before [open]. Null fields are left out. */
    @JvmStatic
    @JvmOverloads
    public fun setUser(name: String? = null, email: String? = null, phone: String? = null) {
        val next = AlmaUser(name, email, phone)
        val changed = synchronized(lock) { (user?.toJson() != next.toJson()).also { user = next } }
        // Same visible user (for example none): the preloaded page is still the right one.
        if (changed) discardPreloaded()
    }

    /** Logout: forgets the user and starts over with a new visitor id. */
    @JvmStatic
    public fun clearUser() {
        synchronized(lock) {
            user = null
            val ctx = appContext
            val fresh = VisitorId.generate()
            visitorId = fresh
            ctx?.getSharedPreferences(PREFS, Context.MODE_PRIVATE)?.edit()?.putString(KEY_VISITOR, fresh)?.apply()
        }
        discardPreloaded()
    }

    /**
     * Optional: loads the chat page in the background so [open] shows it at once. Call after
     * [configure], for example in `Application.onCreate`. The page is reused only if the chat is
     * opened within 10 minutes, with the same configuration and user and with [AlmaTheme.System]
     * (the default). [configure], [setUser] and [clearUser] discard it, and it is released when the
     * system trims memory. Call it again to refresh, for example after [setUser].
     */
    @JvmStatic
    public fun preload(context: Context) {
        check(synchronized(lock) { config != null }) { "Alma.configure(...) must be called before Alma.preload(...)" }
        val app = context.applicationContext
        onMain { startPreload(app) }
    }

    /** Presents the chat full screen. [theme] picks light, dark or the device setting. */
    @JvmStatic
    @JvmOverloads
    public fun open(context: Context, theme: AlmaTheme = AlmaTheme.System) {
        check(synchronized(lock) { config != null }) { "Alma.configure(...) must be called before Alma.open(...)" }
        val intent = Intent(context, AlmaChatActivity::class.java)
            .putExtra(AlmaChatActivity.EXTRA_THEME, theme.name)
        if (context !is android.app.Activity) intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        context.startActivity(intent)
    }

    internal val isConfigured: Boolean get() = synchronized(lock) { config != null }

    internal val baseUrl: String? get() = synchronized(lock) { config?.normalizedBaseUrl }

    internal val applicationContext: Context? get() = synchronized(lock) { appContext }

    /** The page request with the current config, visitor id and user. Null if not configured. */
    internal fun buildRequest(theme: AlmaTheme): AlmaRequest? = synchronized(lock) {
        val cfg = config ?: return null
        AlmaRequestBuilder.build(cfg, currentVisitorId(), user, theme)
    }

    /** Main thread. Hands out the preloaded page if it may be reused for [request], else null. */
    internal fun takePreloaded(request: AlmaRequest): ChatSession? = preloaded.take(request)

    internal fun nowMs(): Long = preloaded.now()

    private fun startPreload(app: Context) {
        val request = buildRequest(AlmaTheme.System) ?: return
        val base = baseUrl ?: return
        preloaded.discard()
        registerTrimCallbacks(app)
        // No WebView provider (or it is being updated): open() reports that; preloading stays silent.
        val session = runCatching { ChatSession.create(app, request, UrlPolicy(base), preloaded.now()) }.getOrNull()
            ?: return
        session.load(request)
        preloaded.put(session)
    }

    private fun discardPreloaded() = onMain { preloaded.discard() }

    private fun onMain(block: () -> Unit) {
        if (Looper.myLooper() == Looper.getMainLooper()) block() else mainHandler.post(block)
    }

    private fun registerTrimCallbacks(app: Context) {
        if (callbacksRegistered) return
        callbacksRegistered = true
        app.registerComponentCallbacks(object : ComponentCallbacks2 {
            override fun onTrimMemory(level: Int) {
                if (PreloadPolicy.shouldRelease(level)) preloaded.discard()
            }

            override fun onConfigurationChanged(newConfig: Configuration) = Unit

            @Deprecated("Deprecated in Java", ReplaceWith(""))
            override fun onLowMemory() {
                preloaded.discard()
            }
        })
    }

    private fun currentVisitorId(): String {
        visitorId?.let { return it }
        val prefs = appContext?.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        val stored = prefs?.getString(KEY_VISITOR, null)
        val id = if (VisitorId.isValid(stored)) stored!! else VisitorId.generate().also {
            prefs?.edit()?.putString(KEY_VISITOR, it)?.apply()
        }
        visitorId = id
        return id
    }
}
