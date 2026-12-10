package se.nomar.alma.internal

import java.util.UUID

/** The visitor id: a UUID without dashes, 32 lowercase hex characters. */
internal object VisitorId {
    private val FORMAT = Regex("^[0-9a-f]{32}$")

    fun generate(): String = UUID.randomUUID().toString().replace("-", "").lowercase()

    fun isValid(value: String?): Boolean = value != null && FORMAT.matches(value)
}
