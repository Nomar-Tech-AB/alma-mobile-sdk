package se.nomar.alma.internal

import org.json.JSONObject

/** A message the app page posts to the SDK (docs/CONTRACT.md, "Page to app"). */
internal sealed interface BridgeMessage {
    data object Ready : BridgeMessage
    data object Close : BridgeMessage
    data class OpenUrl(val url: String) : BridgeMessage
    data class Error(val code: String) : BridgeMessage {
        val isTokenExpired: Boolean get() = code == "token_expired"
    }

    companion object {
        private const val MAX_MESSAGE_CHARS = 16_384

        /** Returns null for anything malformed or unknown, so a newer page never crashes an older SDK. */
        fun parse(json: String?): BridgeMessage? {
            if (json == null || json.length > MAX_MESSAGE_CHARS) return null
            return try {
                val obj = JSONObject(json)
                when (obj.optString("type")) {
                    "ready" -> Ready
                    "close" -> Close
                    "open-url" -> obj.optString("url").takeIf { it.isNotEmpty() }?.let { OpenUrl(it) }
                    "error" -> Error(obj.optString("code"))
                    else -> null
                }
            } catch (_: Exception) {
                null
            }
        }
    }
}
