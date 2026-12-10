# Alma Android SDK

Kotlin library `se.nomar.alma` (minSdk 24) that shows Alma's web chat full screen in a WebView.
Interface: `../docs/CONTRACT.md`. Layout: `:alma` is the library, `:example` a small Compose app.

```kotlin
// Application.onCreate
Alma.configure(this, publicId = "...", appKey = "alma_app_...")
Alma.preload(this)                  // optional: loads the chat in the background, open() is then instant

// any time before opening
Alma.setUser(name = "Anna", email = "anna@example.com")

// from an Activity
Alma.open(this)                       // optional: theme = AlmaTheme.Dark
// from Compose
val openAlma = rememberAlmaChat(); Button(onClick = openAlma) { Text("Support") }

// on logout
Alma.clearUser()
```

Add `Alma.configure` at app start: the chat screen does not open if the process was restarted
without it. `INTERNET` permission is merged in from the library.

`Alma.preload(context)` builds the chat page ahead of time. It is used only if the chat opens within
10 minutes with the same configuration, user and the default `AlmaTheme.System`; `configure`, a
changed `setUser` and `clearUser` discard it, and it is released on `onTrimMemory`. Otherwise `open`
loads the page fresh, as without preloading. While the page loads the screen shows a native skeleton
(ready timeout 20 s).

## Build and test

```
export JAVA_HOME=/opt/homebrew/opt/openjdk@21/libexec/openjdk.jdk/Contents/Home
./gradlew :alma:assembleRelease :alma:testDebugUnitTest :example:assembleDebug
```

## Example app configuration

The example reads `android/local.properties` (git-ignored, never commit a key):

```
alma.publicId=<public id>
alma.appKey=alma_app_...
alma.baseUrl=https://alma-widget.vercel.app
```

Without these it uses the mock server in `../examples/mock-server` (`alma.publicId=demo`, the
mock key, `http://10.0.2.2:3011` = the host as seen from the emulator). Cleartext HTTP is allowed
only for `10.0.2.2`, `localhost` and `127.0.0.1`, through the example's own network security
config. The library ships no such exception.
