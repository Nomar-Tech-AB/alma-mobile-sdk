# Alma Mobile SDK

Alma, Nomar's AI support agent, as a full-screen support chat in iOS and Android apps.

The SDK is a thin native shell around Alma's webchat: the same agent, the same inbox
and the same handovers as the chat on your website. You need an Alma account with a
widget's public id and an app key (`alma_app_…`) from Nomar.

## iOS (Swift Package Manager, iOS 15+)

In Xcode: **File → Add Package Dependencies…**, enter
`https://github.com/Nomar-Tech-AB/alma-mobile-sdk` and pick version `0.2.0` or later.
Or in `Package.swift`:

```swift
.package(url: "https://github.com/Nomar-Tech-AB/alma-mobile-sdk", from: "0.2.0")
// target dependency: .product(name: "AlmaSDK", package: "alma-mobile-sdk")
```

```swift
import AlmaSDK

// at app start
Alma.configure(publicId: "…", appKey: "alma_app_…")
Alma.preload()                                   // optional: open() is then instant

// when the user is known (optional)
Alma.setUser(name: "Anna", email: "anna@example.com")

// UIKit
Alma.open(from: viewController)
// SwiftUI
.almaChat(isPresented: $showSupport)

// on logout
Alma.clearUser()
```

## Android (JitPack, Android 7 / API 24+)

`settings.gradle.kts`:

```kotlin
dependencyResolutionManagement {
    repositories {
        google()
        mavenCentral()
        maven("https://jitpack.io")
    }
}
```

Module `build.gradle.kts`:

```kotlin
dependencies {
    implementation("com.github.Nomar-Tech-AB:alma-mobile-sdk:0.2.0")
}
```

```kotlin
// Application.onCreate
Alma.configure(this, publicId = "…", appKey = "alma_app_…")
Alma.preload(this)                               // optional

Alma.setUser(name = "Anna", email = "anna@example.com")

// from an Activity
Alma.open(this)
// from Compose
val openAlma = rememberAlmaChat(); Button(onClick = openAlma) { Text("Support") }

Alma.clearUser()
```

More detail: [android/README.md](android/README.md). Integration guide in Swedish: [docs/INTEGRATION.sv.md](docs/INTEGRATION.sv.md).

## About the app key

The app key identifies your app to Alma, in the same way the allowed origins do for the
website chat. A key inside an app binary can be extracted, so treat it as public: Alma
rate-limits it, and Nomar can rotate it if it is misused.

## Layout

| Path | What |
|---|---|
| `Package.swift`, `Sources/AlmaSDK/` | iOS SDK (Swift Package) |
| `android/` | Android SDK (Kotlin library) |
| `examples/` | Example apps for both platforms and a mock server |
| `docs/CONTRACT.md` | The interface between the chat page and the SDKs |

## License

MIT, see [LICENSE](LICENSE). Changes: [CHANGELOG.md](CHANGELOG.md).
