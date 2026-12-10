package se.nomar.alma

import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.platform.LocalContext

/**
 * Compose helper: returns a function that opens the chat. Needs Compose on the app's classpath;
 * the rest of the SDK does not.
 *
 * ```
 * val openAlma = rememberAlmaChat()
 * Button(onClick = openAlma) { Text("Support") }
 * ```
 */
@Composable
public fun rememberAlmaChat(theme: AlmaTheme = AlmaTheme.System): () -> Unit {
    val context = LocalContext.current
    return remember(context, theme) { { Alma.open(context, theme) } }
}
