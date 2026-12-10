# CLAUDE.md

Alma Mobile SDK: a full-screen Alma chat for iOS and Android apps. The interface between
the app page and the SDKs is `docs/CONTRACT.md`.

- This repo is **public** (MIT). Never commit secrets, app keys, customer names,
  internal URLs beyond the widget's public origin, or code from Alma's server side.
- The SDK only hosts the webchat. Chat features belong in the webchat, not here.
- iOS: Swift Package at the repo root (`Package.swift`, `Sources/AlmaSDK`), no
  third-party dependencies. Android: Kotlin library in `android/`, no third-party
  dependencies beyond AndroidX. JitPack builds it with `jitpack.yml`.
- Keep the public API small: `configure`, `setUser`, `clearUser`, `preload`, `open`.
  New public calls need a decision from Nomar.
- Release: bump the version in `Sources/AlmaSDK/AlmaConfiguration.swift` and
  `android/alma/build.gradle.kts`, add a `CHANGELOG.md` entry, tag `X.Y.Z` (no `v`).
- Code, comments and docs in English.
