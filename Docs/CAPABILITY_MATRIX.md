# Capability Matrix

This matrix distinguishes tested behavior from hardware-dependent or unverified behavior. Results for one app or device do not establish support for every phone or speaker.

## Android preview

| Area | Status | Notes |
| --- | --- | --- |
| Discovery, connect, playback and phone-audio streaming | Earlier build exercised with a phone and one speaker | Broader phone, Android version, firmware and speaker coverage remains needed; the optimized release build needs live testing. |
| Now Playing, grouping, Favorites and queue | Emulator and simulated-speaker checks; hardware-dependent | Real households and music services may behave differently. |
| Phone audio capture | Source-dependent | Requires user consent, keeps the phone as the source, and some apps block capture. Lock-screen and long-session reliability need more testing. |
| Background controls and volume keys | Android media-session dependent | Android and other active apps determine which session receives events. |
| Android 16 target and optimized signed build | Build, lint, unit tests and signature verified | Real-device testing of the signed build and Play review remain outstanding. |

## macOS

| Area | Status | Notes and validation scope |
| --- | --- | --- |
| UPnP SOAP & XML parsers (`ZoneGroupTopology`, `DIDL-Lite`, `AlarmClock`) | Tested (unit + live) | Covered by `SonosKitTests` (`11/11` passing) and exercised against a live Sonos speaker over Wi-Fi. |
| WAV streaming & PCM encoding (`16-bit` and `24-bit` 48 kHz) | Tested (unit + live) | Header and PCM quantization verified in `SonosKitTests`; 16-bit and 24-bit WAV playback verified live to a Sonos Bedroom speaker. |
| Core Audio Process Tap (`allSystemAudio`) & Mac speaker mute | Verified live (macOS 27.2.1 arm64) | Tested live with `.mutedWhenTapped` and audio level metering. |
| Core Audio Process Tap (`selectedApps`) | Compiled; partial manual check | API `CATapDescription(stereoMixdownOfProcesses:)` builds cleanly; target app must already have an active Core Audio process object. |
| Local file HTTP `Range` streaming & MIME types | Tested (unit); manual file drop pending | MIME mapping verified in `SonosKitTests`; `Range` chunked file serving requires live verification across MP3/FLAC/M4A. |
| Multi-room grouping, Sub/Surround EQ, Soundbar TV Autoplay, Alarms | Hardware-dependent | Implemented against documented Sonos S1/S2 UPnP schemas; Home Theater Sub/Surround/TV actions require a bonded soundbar setup to test live. |
| Live browser/PWA metadata (Brave YouTube Music PWA) | Compiled & unit-tested helpers | Tab enumeration and YouTube oEmbed tested against live Brave PWA via `osascript` and `curl`; in-app Automation prompt relies on macOS TCC grant. |
| macOS 14.4 minimum version & Intel (`x86_64`) runtime | Unverified | Built with `MacOSX26.5.sdk` targeting `arm64-apple-macos14.4`; `x86_64` package is cross-compiled and untested on Intel hardware. |
