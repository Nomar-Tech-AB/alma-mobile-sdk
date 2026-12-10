package se.nomar.alma.internal

import se.nomar.alma.AlmaTheme

internal const val DEFAULT_BASE_URL = "https://alma-widget.vercel.app"
internal const val SDK_VERSION = "0.2.0"

internal const val HEADER_APP_KEY = "X-Alma-App-Key"
internal const val HEADER_VISITOR = "X-Alma-Visitor"
internal const val HEADER_USER = "X-Alma-User"

internal const val MAX_USER_FIELD_CHARS = 200

internal data class AlmaConfig(
    val publicId: String,
    val appKey: String,
    val baseUrl: String = DEFAULT_BASE_URL,
) {
    /** Base URL without trailing slashes. */
    val normalizedBaseUrl: String get() = baseUrl.trimEnd('/')
}

internal data class AlmaUser(
    val name: String? = null,
    val email: String? = null,
    val phone: String? = null,
) {
    /** Null and empty fields are omitted; each field is cut to [MAX_USER_FIELD_CHARS] characters. */
    fun toJson(): String? {
        val fields = listOf("name" to name, "email" to email, "phone" to phone)
            .mapNotNull { (key, value) -> value?.takeIf { it.isNotEmpty() }?.let { key to limit(it) } }
        if (fields.isEmpty()) return null
        return fields.joinToString(prefix = "{", postfix = "}", separator = ",") { (key, value) ->
            "\"$key\":${jsonString(value)}"
        }
    }

    private fun limit(value: String): String =
        if (value.codePointCount(0, value.length) <= MAX_USER_FIELD_CHARS) {
            value
        } else {
            value.substring(0, value.offsetByCodePoints(0, MAX_USER_FIELD_CHARS))
        }

    private fun jsonString(value: String): String {
        val out = StringBuilder("\"")
        for (c in value) {
            when {
                c == '"' -> out.append("\\\"")
                c == '\\' -> out.append("\\\\")
                c == '\n' -> out.append("\\n")
                c == '\r' -> out.append("\\r")
                c == '\t' -> out.append("\\t")
                c < ' ' -> out.append(String.format("\\u%04x", c.code))
                else -> out.append(c)
            }
        }
        return out.append('"').toString()
    }
}

internal data class AlmaRequest(val url: String, val headers: Map<String, String>)

internal object AlmaRequestBuilder {
    fun build(
        config: AlmaConfig,
        visitorId: String,
        user: AlmaUser?,
        theme: AlmaTheme,
        sdkVersion: String = SDK_VERSION,
    ): AlmaRequest {
        val url = "${config.normalizedBaseUrl}/m/${percentEncode(config.publicId)}" +
            "?platform=android&sdk=${percentEncode(sdkVersion)}&theme=${theme.wireValue}"
        val headers = LinkedHashMap<String, String>()
        headers[HEADER_APP_KEY] = config.appKey
        headers[HEADER_VISITOR] = visitorId
        user?.toJson()?.let { headers[HEADER_USER] = Base64Url.encode(it) }
        return AlmaRequest(url, headers)
    }

    /** Percent-encodes everything except RFC 3986 unreserved characters. */
    fun percentEncode(value: String): String {
        val out = StringBuilder()
        for (b in value.toByteArray(Charsets.UTF_8)) {
            val c = b.toInt() and 0xff
            val unreserved = c in 'A'.code..'Z'.code || c in 'a'.code..'z'.code ||
                c in '0'.code..'9'.code || c == '-'.code || c == '.'.code || c == '_'.code || c == '~'.code
            if (unreserved) out.append(c.toChar()) else out.append('%').append("%02X".format(c))
        }
        return out.toString()
    }

}
