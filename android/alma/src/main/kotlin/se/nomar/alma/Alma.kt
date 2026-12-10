package se.nomar.alma

import android.content.Context
import android.content.Intent
import se.nomar.alma.internal.AlmaConfig
import se.nomar.alma.internal.AlmaRequest
import se.nomar.alma.internal.AlmaRequestBuilder
import se.nomar.alma.internal.AlmaUser
import se.nomar.alma.internal.DEFAULT_BASE_URL
import se.nomar.alma.internal.VisitorId

/**
 * Alma, Nomar's AI support chat, as a full-screen screen in your app.
 *
 * ```
 * Alma.configure(applicationContext, publicId = "...", appKey = "alma_app_...")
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
    }

    /** Optional, any time before [open]. Null fields are left out. */
    @JvmStatic
    @JvmOverloads
    public fun setUser(name: String? = null, email: String? = null, phone: String? = null) {
        synchronized(lock) { user = AlmaUser(name, email, phone) }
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

    /** The page request with the current config, visitor id and user. Null if not configured. */
    internal fun buildRequest(theme: AlmaTheme): AlmaRequest? = synchronized(lock) {
        val cfg = config ?: return null
        AlmaRequestBuilder.build(cfg, currentVisitorId(), user, theme)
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
