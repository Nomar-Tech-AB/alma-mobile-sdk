package se.nomar.alma.internal

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class BridgeMessageTest {
    @Test fun readyAndClose() {
        assertEquals(BridgeMessage.Ready, BridgeMessage.parse("{\"type\":\"ready\"}"))
        assertEquals(BridgeMessage.Close, BridgeMessage.parse("{\"type\":\"close\"}"))
    }

    @Test fun openUrl() {
        assertEquals(
            BridgeMessage.OpenUrl("https://nomar.se"),
            BridgeMessage.parse("{\"type\":\"open-url\",\"url\":\"https://nomar.se\"}"),
        )
        assertNull(BridgeMessage.parse("{\"type\":\"open-url\"}"))
        assertNull(BridgeMessage.parse("{\"type\":\"open-url\",\"url\":\"\"}"))
    }

    @Test fun errorCodes() {
        val expired = BridgeMessage.parse("{\"type\":\"error\",\"code\":\"token_expired\"}") as BridgeMessage.Error
        assertTrue(expired.isTokenExpired)
        val invalid = BridgeMessage.parse("{\"type\":\"error\",\"code\":\"app_key_invalid\"}") as BridgeMessage.Error
        assertEquals("app_key_invalid", invalid.code)
        assertFalse(invalid.isTokenExpired)
    }

    @Test fun extraFieldsAreIgnored() {
        assertEquals(BridgeMessage.Ready, BridgeMessage.parse("{\"type\":\"ready\",\"future\":1}"))
    }

    @Test fun malformedOrUnknownIsNull() {
        assertNull(BridgeMessage.parse(null))
        assertNull(BridgeMessage.parse(""))
        assertNull(BridgeMessage.parse("not json"))
        assertNull(BridgeMessage.parse("[1,2]"))
        assertNull(BridgeMessage.parse("{\"type\":\"launch-rocket\"}"))
        assertNull(BridgeMessage.parse("{}"))
        assertNull(BridgeMessage.parse("{\"type\":\"open-url\",\"url\":\"" + "a".repeat(20_000) + "\"}"))
    }
}
