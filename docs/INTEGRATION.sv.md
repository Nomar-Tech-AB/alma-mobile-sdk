# Integrera Alma i din app

Den här guiden är för utvecklarna som bygger appen. Alma öppnas som en chatt i helskärm
inne i appen. Användaren lämnar aldrig appen, och ingen webbläsare öppnas. Chatten är
samma som på er webbplats: samma AI-agent, samma kunskapsbas, och samtal och ärenden
hamnar i samma inkorg i Nexus.

## Det här behöver ni från Nomar

| | Vad |
|---|---|
| Publikt id | Er widgets id, samma som i webbchattens skript. |
| Appnyckel | `alma_app_…`, en per widget. Nomar skapar den, och kan byta ut den. |

Krav: iOS 15 eller senare och Android 7 (API 24) eller senare. SDK:t har inga
beroenden utöver Apples ramverk och AndroidX.

## iOS

Lägg till paketet i Xcode under **File → Add Package Dependencies…** med adressen
`https://github.com/Nomar-Tech-AB/alma-mobile-sdk` och version `0.2.0` eller senare.

```swift
import AlmaSDK

// När appen startar, till exempel i App.init eller application(_:didFinishLaunchingWithOptions:)
Alma.configure(publicId: "ERT_PUBLIKA_ID", appKey: "alma_app_…")
Alma.preload()   // valfritt: laddar chatten i bakgrunden så att den öppnas direkt

// När användaren är inloggad (valfritt)
Alma.setUser(name: "Anna Andersson", email: "anna@example.com", phone: "+46701234567")

// Öppna chatten från UIKit
Alma.open(from: viewController)

// eller från SwiftUI
Button("Support") { showSupport = true }
    .almaChat(isPresented: $showSupport)

// När användaren loggar ut
Alma.clearUser()
```

## Android

Lägg till JitPack i `settings.gradle.kts`:

```kotlin
dependencyResolutionManagement {
    repositories {
        google()
        mavenCentral()
        maven("https://jitpack.io")
    }
}
```

och beroendet i modulens `build.gradle.kts`:

```kotlin
implementation("com.github.Nomar-Tech-AB:alma-mobile-sdk:0.2.0")
```

```kotlin
// Application.onCreate
Alma.configure(this, publicId = "ERT_PUBLIKA_ID", appKey = "alma_app_…")
Alma.preload(this)   // valfritt

// När användaren är inloggad (valfritt)
Alma.setUser(name = "Anna Andersson", email = "anna@example.com", phone = "+46701234567")

// Öppna chatten från en Activity
Alma.open(this)                          // eller Alma.open(this, AlmaTheme.Dark)

// eller från Compose
val openAlma = rememberAlmaChat()
Button(onClick = openAlma) { Text("Support") }

// När användaren loggar ut
Alma.clearUser()
```

`Alma.configure` måste anropas i `Application.onCreate`. Annars kan chatten inte öppnas
igen om Android har startat om appens process. Behörigheten `INTERNET` följer med
biblioteket.

## Bra att veta

- **Inloggad användare.** Med `setUser` slipper användaren skriva sitt namn och sin
  e-post. Ett ärende som chatten lämnar över till er får kontaktuppgifterna direkt.
- **Samtal som finns kvar.** SDK:t sparar ett anonymt besöks-id på enheten (i Keychain
  på iOS, i appens lagring på Android). Tidigare samtal finns därför kvar när chatten
  öppnas igen. `clearUser()` skapar ett nytt id, så nästa person på samma enhet ser
  inte de gamla samtalen.
- **Förladdning.** `preload()` används bara om chatten öppnas inom 10 minuter med samma
  användare. Annars laddas den som vanligt. Medan sidan laddar visas en
  platshållare i appen.
- **Ljust och mörkt läge.** Chatten följer enhetens läge. Färgerna kommer från
  widgetens inställningar, så de matchar webbchatten.
- **Länkar.** Länkar i chatten öppnas i Safari, i Custom Tabs eller i telefonens app för
  samtal eller e-post. De öppnas aldrig inne i chattfönstret.
- **Appnyckeln.** Nyckeln ligger i appen och går att plocka ut ur den, precis som
  webbchattens publika id. Den är ingen hemlighet. Alma begränsar hur ofta den får
  användas, och Nomar byter ut den om den missbrukas. Hämta den gärna från er egen
  konfiguration i stället för att skriva den direkt i koden, så att ett byte inte
  kräver en ny release.

## Testa utan riktig nyckel

Exempelappar finns i `examples/ios` och `android/example`, och en lokal testserver med en
testnyckel i `examples/mock-server`. Hur Android-exemplet konfigureras står i
`android/README.md`.

## Frågor

Hör av er till er kontakt på Nomar.
