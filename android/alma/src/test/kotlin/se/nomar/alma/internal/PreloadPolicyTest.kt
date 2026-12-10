package se.nomar.alma.internal

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertSame
import org.junit.Assert.assertTrue
import org.junit.Test
import se.nomar.alma.AlmaTheme

class PreloadPolicyTest {
    private val config = AlmaConfig("pub123", "alma_app_key", "https://alma-widget.vercel.app")
    private val visitor = "0123456789abcdef0123456789abcdef"
    private fun request(
        user: AlmaUser? = null,
        theme: AlmaTheme = AlmaTheme.System,
        cfg: AlmaConfig = config,
        visitorId: String = visitor,
    ) = AlmaRequestBuilder.build(cfg, visitorId, user, theme)

    private class Fake(
        override val key: AlmaRequest,
        override val startedAtMs: Long,
        override var healthy: Boolean = true,
    ) : Preloaded {
        var destroyed = false
        override fun destroy() { destroyed = true }
    }

    private val minute = 60_000L

    @Test fun reusesSameRequestWithinTenMinutes() {
        val r = request()
        assertTrue(PreloadPolicy.isReusable(r, request(), 0, 9 * minute + 59_000, true))
        assertTrue(PreloadPolicy.isReusable(r, request(), 0, 0, true))
    }

    @Test fun rejectsTenMinutesOrOlder() {
        val r = request()
        assertFalse(PreloadPolicy.isReusable(r, r, 0, 10 * minute, true))
        assertFalse(PreloadPolicy.isReusable(r, r, 0, 11 * minute, true))
    }

    @Test fun rejectsClockGoingBackwards() {
        val r = request()
        assertFalse(PreloadPolicy.isReusable(r, r, 1000, 500, true))
    }

    @Test fun rejectsDifferentUserThemeConfigOrVisitor() {
        val base = request()
        assertFalse(PreloadPolicy.isReusable(base, request(user = AlmaUser(name = "Anna")), 0, 1, true))
        assertFalse(PreloadPolicy.isReusable(base, request(theme = AlmaTheme.Dark), 0, 1, true))
        assertFalse(PreloadPolicy.isReusable(base, request(cfg = config.copy(appKey = "alma_app_other")), 0, 1, true))
        assertFalse(PreloadPolicy.isReusable(base, request(cfg = config.copy(publicId = "other")), 0, 1, true))
        assertFalse(PreloadPolicy.isReusable(base, request(cfg = config.copy(baseUrl = "http://localhost:3003")), 0, 1, true))
        assertFalse(PreloadPolicy.isReusable(base, request(visitorId = "f".repeat(32)), 0, 1, true))
    }

    @Test fun rejectsUnhealthy() {
        val r = request()
        assertFalse(PreloadPolicy.isReusable(r, r, 0, 1, false))
    }

    @Test fun trimMemoryLevels() {
        assertFalse(PreloadPolicy.shouldRelease(5))  // RUNNING_MODERATE
        assertTrue(PreloadPolicy.shouldRelease(10))  // RUNNING_LOW
        assertTrue(PreloadPolicy.shouldRelease(15))  // RUNNING_CRITICAL
        assertFalse(PreloadPolicy.shouldRelease(20)) // UI_HIDDEN: just backgrounded
        assertTrue(PreloadPolicy.shouldRelease(40))  // BACKGROUND
        assertTrue(PreloadPolicy.shouldRelease(80))  // COMPLETE
    }

    @Test fun slotHandsOutOnceAndEmpties() {
        var now = 0L
        val slot = PreloadSlot<Fake> { now }
        val item = Fake(request(), 0)
        slot.put(item)
        now = minute
        assertSame(item, slot.take(request()))
        assertFalse(item.destroyed)
        assertNull(slot.take(request()))
        assertTrue(slot.isEmpty)
    }

    @Test fun slotDestroysStaleAndMismatched() {
        var now = 0L
        val slot = PreloadSlot<Fake> { now }

        val stale = Fake(request(), 0)
        slot.put(stale)
        now = 10 * minute
        assertNull(slot.take(request()))
        assertTrue(stale.destroyed)

        val other = Fake(request(), now)
        slot.put(other)
        assertNull(slot.take(request(user = AlmaUser(email = "a@b.se"))))
        assertTrue(other.destroyed)

        val sick = Fake(request(), now, healthy = false)
        slot.put(sick)
        assertNull(slot.take(request()))
        assertTrue(sick.destroyed)
    }

    @Test fun discardAndReplaceDestroy() {
        val slot = PreloadSlot<Fake> { 0 }
        val first = Fake(request(), 0)
        slot.put(first)
        val second = Fake(request(), 0)
        slot.put(second) // replaced
        assertTrue(first.destroyed)
        slot.discard()   // configure / setUser / clearUser
        assertTrue(second.destroyed)
        assertTrue(slot.isEmpty)
        assertEquals(null, slot.take(request()))
    }
}
