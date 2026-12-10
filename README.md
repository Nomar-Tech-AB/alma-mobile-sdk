# Alma Mobile SDK

Alma, Nomar's AI support agent, as a full-screen chat in iOS and Android apps.

The SDK is a thin native shell around Alma's webchat: the same agent, the same inbox
in Nexus and the same handovers as the chat on the customer's website.

**Status:** planning. See [docs/PLAN.md](docs/PLAN.md).

## Layout

| Path | What |
|---|---|
| `Package.swift`, `Sources/AlmaSDK/` | iOS SDK (Swift Package) |
| `android/` | Android SDK (Kotlin library) |
| `examples/` | Example apps for both platforms |
| `docs/` | Plan and integration guide |

The server side (the app page `/m/[publicId]` and app keys) lives in the `alma` repo,
in `widget/`.
