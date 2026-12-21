# Changelog

Version numbers come from `VERSION` and `BUILD_NUMBER`. Release tags use `vMAJOR.MINOR.PATCH`.

## Unreleased

- Added an experimental Android app with speaker discovery, Now Playing, playback and volume controls, room grouping, Favorites, queue playback, and phone-audio streaming.
- Prepare signed Android release APK and App Bundle artifacts alongside the macOS archives.

## 1.0.0 — 2026-12-14, build 1

- Initial public release of SonosController for macOS (Swift 6, macOS 14.4+).
- Added non-activating menu bar panel (`NSPanel`) that opens over any Desktop Space or full-screen app without switching spaces, paired with a multi-section desktop controller window.
- Added native Mac system and per-app audio capture via Core Audio Process Taps (`CATapDescription`), serving 16-bit and 24-bit 48 kHz WAV over a local HTTP server with 20 ms silence keepalive and optional Mac speaker muting.
- Added stream auto-reconnect watchdog and live metadata/artwork resolution for Spotify, Apple Music, VLC, MediaRemote, and browsers/PWAs (including YouTube and YouTube Music).
- Added local Sonos UPnP engine supporting SSDP, Bonjour (`_sonos._tcp`), direct IP connect, `/24` port-1400 scan, GENA `NOTIFY` event subscriptions, playback transport, queue management and drag-reorder, browsing, local audio file HTTP `Range` playback, custom radio URLs, room grouping, saved scenes, EQ, stereo balance, smooth volume ramp, Line-In gain, home theater settings, TV Autoplay, alarms, sleep timers, room rename, status LED, touch control lock, and Launch at Login.
- Added sample-data SwiftUI screenshot renderer, unit test suite, arm64/x86_64 build packaging, and SHA-256 verification scripts.
