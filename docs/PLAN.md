# Plan — Alma Mobile SDK

Status: v0.1.0 built 2026-12-10. iOS and Android SDKs on `main` here (tested against the mock); server side on branch `mobile-sdk` in `alma`, not merged, migration not applied. Open items in the vault note `Projekt — Alma Mobile SDK`.

## Goal

A customer's iOS or Android app opens Alma as a **full-screen support chat** with one
call. The chat is Alma's existing webchat, served by `alma-widget` in a WebView; the
SDK is a thin native shell around it. Same agent, same inbox in Nexus, same
handovers and tickets as the website chat.

```swift
Alma.configure(publicId: "…", appKey: "…")
Alma.setUser(name: "Anna", email: "anna@example.se")   // optional
Alma.open(from: viewController)
```

```kotlin
Alma.configure(context, publicId = "…", appKey = "…")
Alma.setUser(name = "Anna", email = "anna@example.se")  // optional
Alma.open(activity)
```

## Why this shape

- The widget already has a full-page chat authorised by a signed token instead of the
  embedding page's origin: `/c/[token]` ("Fortsätt samtalet",
  `alma/widget/app/c/[token]/`). The app page follows the same pattern.
- One chat UI to maintain. Everything the widget gains (forms, GIFs, languages,
  threads, receipts) reaches the apps without an SDK release.
- Native chat UI against a public API was considered and rejected for v1: it doubles
  every widget feature on two platforms.

## Not in v1

Push notifications, native chat UI, offline mode, unread badge outside the chat.
Push is the likely v2: Alma's webhooks to the customer's backend, which sends the push
with its own APNs/FCM keys. Nomar never holds those keys.

## Work

### A. alma-widget (repo `alma`, Todoist project Nexus, section Widget)

1. **App key per widget.** A new field next to `allowed_origins`
   (`widget/lib/widget/origins.ts`, `store.ts`), generated and rotatable in Widget
   Studio (admin portal). Stored hashed. Gives the same protection as the origin
   check and no more: a key in an app binary can be extracted. Real protection is
   the rate limit (`lib/widget/rate-limit.ts`) and rotation. Migration in Supabase.
2. **App page `/m/[publicId]`.** Full-screen, panel open, no launcher, close button
   instead of minimise. Built on `HostedChat` from `/c/[token]`. The SDK passes the
   key in a header on the first load; the page mints a short-lived app token (like
   `mintHostToken` / `readLinkToken` in `lib/widget/token.ts`) that the session
   route accepts in place of the host token.
3. **Visitor id and contact from the app.** The session route accepts a `visitor_id`
   from the SDK (stable, kept in Keychain / DataStore) so threads survive a cleared
   WebView. Optional name, e-mail and phone are written as the conversation's contact,
   so a ticket opens at once instead of waiting in `waiting_tickets`.
4. **Native bridge.** The page tells the app `ready`, `close` and `open-url` through
   `window.webkit.messageHandlers.alma` (iOS) and `AlmaAndroid` (Android), falling
   back to nothing in a browser. `origin` on the conversation records `channel: app`
   and platform so Nexus can show where it came from.

### B. iOS SDK (this repo, Swift Package at the root)

5. `AlmaSDK` package, iOS 15+: `configure`, `setUser`, `clearUser`, `open`.
   `WKWebView` in a full-screen view controller, safe areas, keyboard, dark mode,
   file and photo upload, external links in Safari, bridge messages. SwiftUI
   wrapper `AlmaChatView`.
6. Example app in `examples/ios`.

### C. Android SDK (this repo, `android/`)

7. `se.nomar.alma` library, minSdk 24: same API. `WebView` in an Activity,
   insets, keyboard (`adjustResize`), dark mode, file chooser
   (`onShowFileChooser`), external links in Custom Tabs, bridge.
   Compose wrapper `AlmaChat()`.
8. Example app in `examples/android`.

### D. Release

9. Integration guide in `docs/` (Swedish and English), versioning, changelog.
10. Distribution: see decision M1.

## Decisions

| # | Question | Proposal | Status |
|---|---|---|---|
| M1 | How customers get the SDK. Every Nomar repo is private; SPM and Gradle need a reachable source. | Make this repo public once v1 works (it holds only SDK code, no secrets, no Alma internals). Android via JitPack from the same repo, Maven Central later. | Open |
| M2 | App page path | `/m/[publicId]` | Open |
| M3 | Minimum OS | iOS 15, Android 7 (API 24) | Open |
| M4 | Who asked, and is it their own app with their own developers? | — | Open (Gustav) |

## Estimate

Rough estimate by Claude 2026-12-10, not measured: A 3–4 days, B 3–5 days,
C 3–5 days, D 2–3 days. About 2–3 weeks for one person.
