package se.nomar.alma.internal

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class UrlPolicyTest {
    private val policy = UrlPolicy("https://alma-widget.vercel.app/")

    @Test fun staysInAppOnTheMobilePage() {
        assertTrue(policy.isInApp("https://alma-widget.vercel.app/m/abc?platform=android&sdk=0.1.0&theme=dark"))
        assertTrue(policy.isInApp("HTTPS://Alma-Widget.Vercel.App:443/m/abc"))
    }

    @Test fun everythingElseGoesOut() {
        assertFalse(policy.isInApp("https://alma-widget.vercel.app/api/v1/widget/session"))
        assertFalse(policy.isInApp("https://alma-widget.vercel.app/m"))
        assertFalse(policy.isInApp("https://alma-widget.vercel.app/m/../admin"))
        assertFalse(policy.isInApp("http://alma-widget.vercel.app/m/abc"))
        assertFalse(policy.isInApp("https://alma-widget.vercel.app:8443/m/abc"))
        assertFalse(policy.isInApp("https://evil.example/m/abc"))
        assertFalse(policy.isInApp("https://alma-widget.vercel.app@evil.example/m/abc"))
        assertFalse(policy.isInApp("https://alma-widget.vercel.app.evil.example/m/abc"))
        assertFalse(policy.isInApp("javascript:alert(1)"))
        assertFalse(policy.isInApp("not a url"))
    }

    @Test fun localBaseUrlWithPort() {
        val local = UrlPolicy("http://10.0.2.2:3011")
        assertTrue(local.isInApp("http://10.0.2.2:3011/m/demo?platform=android"))
        assertFalse(local.isInApp("http://10.0.2.2:3012/m/demo"))
    }

    @Test fun externalAllowList() {
        assertEquals(ExternalTarget.Browser, UrlPolicy.classifyExternal("https://nomar.se"))
        assertEquals(ExternalTarget.Browser, UrlPolicy.classifyExternal("HTTP://nomar.se/x"))
        assertEquals(ExternalTarget.Mail, UrlPolicy.classifyExternal("mailto:test@example.com"))
        assertEquals(ExternalTarget.Phone, UrlPolicy.classifyExternal("tel:+46700000000"))
        assertEquals(ExternalTarget.Blocked, UrlPolicy.classifyExternal("javascript:alert(1)"))
        assertEquals(ExternalTarget.Blocked, UrlPolicy.classifyExternal("intent://scan/#Intent;scheme=zxing;end"))
        assertEquals(ExternalTarget.Blocked, UrlPolicy.classifyExternal("file:///etc/passwd"))
        assertEquals(ExternalTarget.Blocked, UrlPolicy.classifyExternal("content://x/y"))
        assertEquals(ExternalTarget.Blocked, UrlPolicy.classifyExternal("https://"))
        assertEquals(ExternalTarget.Blocked, UrlPolicy.classifyExternal("nonsense"))
    }
}
