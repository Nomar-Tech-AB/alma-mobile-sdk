package se.nomar.alma.internal

import java.util.Base64
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import se.nomar.alma.AlmaTheme

class AlmaRequestTest {
    private val config = AlmaConfig("pub123", "alma_app_key", "https://alma-widget.vercel.app/")
    private val visitor = "0123456789abcdef0123456789abcdef"

    private fun decode(value: String) = String(Base64.getUrlDecoder().decode(value), Charsets.UTF_8)

    @Test fun base64urlKnownVectors() {
        assertEquals("", Base64Url.encode(""))
        assertEquals("Zg", Base64Url.encode("f"))
        assertEquals("Zm8", Base64Url.encode("fo"))
        assertEquals("Zm9v", Base64Url.encode("foo"))
        assertEquals("Zm9vYg", Base64Url.encode("foob"))
        assertEquals("Zm9vYmE", Base64Url.encode("fooba"))
        assertEquals("Zm9vYmFy", Base64Url.encode("foobar"))
    }

    @Test fun base64urlUsesUrlAlphabetWithoutPadding() {
        val bytes = byteArrayOf(0xfb.toByte(), 0xff.toByte(), 0xfe.toByte(), 0xfb.toByte())
        val encoded = Base64Url.encode(bytes)
        assertEquals("-__--w", encoded)
        assertFalse(encoded.contains('=') || encoded.contains('+') || encoded.contains('/'))
    }

    @Test fun base64urlRoundTripsUtf8() {
        val text = "{\"name\":\"Åsa Öberg 😀\"}"
        assertEquals(text, decode(Base64Url.encode(text)))
    }

    @Test fun urlHasPlatformSdkAndTheme() {
        val request = AlmaRequestBuilder.build(config, visitor, null, AlmaTheme.Dark, "1.2.3")
        assertEquals("https://alma-widget.vercel.app/m/pub123?platform=android&sdk=1.2.3&theme=dark", request.url)
    }

    @Test fun themeWireValues() {
        assertEquals("light", AlmaTheme.Light.wireValue)
        assertEquals("dark", AlmaTheme.Dark.wireValue)
        assertEquals("system", AlmaTheme.System.wireValue)
    }

    @Test fun publicIdIsPercentEncodedInThePath() {
        val request = AlmaRequestBuilder.build(AlmaConfig("a b/ö", "k"), visitor, null, AlmaTheme.System)
        assertTrue(request.url, request.url.contains("/m/a%20b%2F%C3%B6?"))
    }

    @Test fun headersWithoutUser() {
        val headers = AlmaRequestBuilder.build(config, visitor, null, AlmaTheme.System).headers
        assertEquals("alma_app_key", headers["X-Alma-App-Key"])
        assertEquals(visitor, headers["X-Alma-Visitor"])
        assertFalse(headers.containsKey("X-Alma-User"))
    }

    @Test fun emptyUserOmitsHeader() {
        val headers = AlmaRequestBuilder.build(config, visitor, AlmaUser(null, "", null), AlmaTheme.System).headers
        assertFalse(headers.containsKey("X-Alma-User"))
    }

    @Test fun userHeaderIsBase64urlJsonWithoutNulls() {
        val user = AlmaUser(name = "Åsa \"A\"", email = "asa@example.com", phone = null)
        val header = AlmaRequestBuilder.build(config, visitor, user, AlmaTheme.System).headers.getValue("X-Alma-User")
        assertFalse(header.contains('='))
        assertEquals("{\"name\":\"Åsa \\\"A\\\"\",\"email\":\"asa@example.com\"}", decode(header))
    }

    @Test fun userFieldsAreCutAt200Characters() {
        val json = AlmaUser(name = "x".repeat(500)).toJson()!!
        assertEquals("{\"name\":\"${"x".repeat(200)}\"}", json)
    }

    @Test fun cuttingNeverSplitsASurrogatePair() {
        val json = AlmaUser(name = "😀".repeat(300)).toJson()!!
        assertEquals("{\"name\":\"${"😀".repeat(200)}\"}", json)
    }

    @Test fun controlCharactersAreEscaped() {
        assertEquals("{\"name\":\"a\\nb\\u0001\"}", AlmaUser(name = "a\nb\u0001").toJson())
    }

    @Test fun nullWhenNothingToSend() {
        assertNull(AlmaUser().toJson())
    }
}
