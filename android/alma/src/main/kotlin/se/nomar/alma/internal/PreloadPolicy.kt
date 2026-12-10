package se.nomar.alma.internal

/** Rules for reusing a page loaded ahead of time by `Alma.preload`. Pure, so it is unit-tested. */
internal object PreloadPolicy {
    /** A preloaded page older than this is thrown away: its app token (12 h) and the page state may be stale. */
    const val MAX_AGE_MS = 10 * 60 * 1000L

    /** ComponentCallbacks2.TRIM_MEMORY_RUNNING_LOW. */
    private const val TRIM_RUNNING_LOW = 10

    /** ComponentCallbacks2.TRIM_MEMORY_UI_HIDDEN: fires on every trip to the background, so it is not a memory signal. */
    private const val TRIM_UI_HIDDEN = 20

    /**
     * Reusable when it is healthy, was built from exactly the request the chat would send now
     * (same configuration, visitor, user and theme) and is younger than [MAX_AGE_MS].
     */
    fun isReusable(
        preloadedKey: AlmaRequest,
        wanted: AlmaRequest,
        startedAtMs: Long,
        nowMs: Long,
        healthy: Boolean,
    ): Boolean {
        if (!healthy) return false
        val age = nowMs - startedAtMs
        if (age < 0 || age >= MAX_AGE_MS) return false
        return preloadedKey == wanted
    }

    /** Whether an `onTrimMemory(level)` should release the preloaded page. */
    fun shouldRelease(level: Int): Boolean = level >= TRIM_RUNNING_LOW && level != TRIM_UI_HIDDEN
}

/** Something that can sit in a [PreloadSlot]. */
internal interface Preloaded {
    val key: AlmaRequest
    val startedAtMs: Long

    /** False once the page failed to load or its render process died. */
    val healthy: Boolean
    fun destroy()
}

/** Holds at most one preloaded page. Main thread only. */
internal class PreloadSlot<T : Preloaded>(
    private val clock: () -> Long = { System.nanoTime() / 1_000_000 },
) {
    private var item: T? = null

    val isEmpty: Boolean get() = item == null

    fun now(): Long = clock()

    fun put(value: T) {
        discard()
        item = value
    }

    /** Hands out the page if it may be reused for [wanted]; otherwise destroys it. The slot is empty afterwards. */
    fun take(wanted: AlmaRequest): T? {
        val held = item ?: return null
        item = null
        if (PreloadPolicy.isReusable(held.key, wanted, held.startedAtMs, clock(), held.healthy)) return held
        held.destroy()
        return null
    }

    fun discard() {
        item?.destroy()
        item = null
    }
}
