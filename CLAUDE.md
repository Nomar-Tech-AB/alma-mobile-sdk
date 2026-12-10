# CLAUDE.md

Alma Mobile SDK: a full-screen Alma chat for iOS and Android apps. Plan and decisions
in `docs/PLAN.md`; vault note `Projekt — Alma Mobile SDK` in `nomar-brain`.

- This repo may become **public** (decision M1). Never commit secrets, customer
  names, internal URLs beyond the widget's public origin, or code from `alma`.
- The SDK only hosts the webchat. Chat features belong in `alma/widget`, not here.
  The server side (app page `/m/[publicId]`, app keys, session route) is in the
  `alma` repo; its `STATUS.md` is the source of truth for the widget.
- iOS: Swift Package at the repo root (`Package.swift`, `Sources/AlmaSDK`), no
  third-party dependencies. Android: Kotlin library in `android/`, no third-party
  dependencies beyond AndroidX.
- Keep the public API small: `configure`, `setUser`, `clearUser`, `open`. Any new
  public call is a decision for Gustav.
- Todoist project: Alma Mobile SDK. Server tasks go in Nexus, section Widget.
- Code, comments and docs in English; the customer-facing guide in Swedish and English.
