package se.nomar.alma.internal

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class VisitorIdTest {
    @Test fun generatedIdIs32LowercaseHex() {
        repeat(50) {
            val id = VisitorId.generate()
            assertEquals(32, id.length)
            assertTrue(id, VisitorId.isValid(id))
            assertEquals(id.lowercase(), id)
        }
    }

    @Test fun generatedIdsDiffer() {
        assertNotEquals(VisitorId.generate(), VisitorId.generate())
    }

    @Test fun validation() {
        assertFalse(VisitorId.isValid(null))
        assertFalse(VisitorId.isValid(""))
        assertFalse(VisitorId.isValid("ABCDEF0123456789abcdef0123456789"))
        assertFalse(VisitorId.isValid("0123456789abcdef0123456789abcde"))
        assertFalse(VisitorId.isValid("0123456789abcdef0123456789abcdeg"))
        assertFalse(VisitorId.isValid("01234567-89ab-cdef-0123-456789abcdef"))
    }
}
