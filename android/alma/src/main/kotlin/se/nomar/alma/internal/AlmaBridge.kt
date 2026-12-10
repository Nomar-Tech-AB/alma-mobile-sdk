package se.nomar.alma.internal

import android.os.Handler
import android.os.Looper
import android.webkit.JavascriptInterface

/** Exposed to the page as `window.AlmaAndroid`. WebView calls it on a background thread. */
internal class AlmaBridge(private val onMessage: (BridgeMessage) -> Unit) {
    private val main = Handler(Looper.getMainLooper())

    @JavascriptInterface
    fun postMessage(json: String?) {
        val message = BridgeMessage.parse(json) ?: return
        main.post { onMessage(message) }
    }

    companion object {
        const val NAME = "AlmaAndroid"
    }
}
