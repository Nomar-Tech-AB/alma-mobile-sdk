# Changelog

## 0.2.0 — 2026-12-10

- `preload()` loads the chat in the background so `open()` is instant.
- Native skeleton while the page loads, then a cross-fade.
- Ready timeout raised from 10 s to 20 s.
- iOS: no form accessory bar above the keyboard.
- Android: edge-to-edge system bars.

## 0.1.0 — 2026-12-10

- First version: full-screen Alma chat in a WebView with `configure`, `setUser`,
  `clearUser` and `open`, on iOS 15+ and Android 7+ (API 24).
