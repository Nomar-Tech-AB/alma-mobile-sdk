package se.nomar.alma.internal

import java.net.URI

internal enum class ExternalTarget { Browser, Mail, Phone, Blocked }

/** Decides what stays in the WebView and what is handed to the system. */
internal class UrlPolicy(baseUrl: String) {
    private val base: URI? = runCatching { URI(baseUrl.trimEnd('/')) }.getOrNull()

    /** True only for pages on the same origin as the base URL, under `/m/`. */
    fun isInApp(url: String): Boolean {
        val base = base ?: return false
        val uri = runCatching { URI(url).normalize() }.getOrNull() ?: return false
        val host = uri.host ?: return false
        return uri.scheme.equals(base.scheme, ignoreCase = true) &&
            host.equals(base.host, ignoreCase = true) &&
            port(uri) == port(base) &&
            uri.path?.startsWith("/m/") == true
    }

    private fun port(uri: URI): Int = when {
        uri.port != -1 -> uri.port
        uri.scheme.equals("https", ignoreCase = true) -> 443
        uri.scheme.equals("http", ignoreCase = true) -> 80
        else -> -1
    }

    companion object {
        /** http/https go to Custom Tabs, mailto and tel to the system. Everything else is dropped. */
        fun classifyExternal(url: String): ExternalTarget {
            val uri = runCatching { URI(url) }.getOrNull() ?: return ExternalTarget.Blocked
            return when (uri.scheme?.lowercase()) {
                "http", "https" -> if (uri.host.isNullOrEmpty()) ExternalTarget.Blocked else ExternalTarget.Browser
                "mailto" -> ExternalTarget.Mail
                "tel" -> ExternalTarget.Phone
                else -> ExternalTarget.Blocked
            }
        }
    }
}
