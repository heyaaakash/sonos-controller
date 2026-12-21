# Android development plan (historical)

This is the original planning document, not a current feature list or release claim. Some milestones have since been implemented and others remain unverified or unbuilt. See the [Android guide](../android/README.md), [feature guide](FEATURES.md), and [capability matrix](CAPABILITY_MATRIX.md) for current status.

## Goal

Build a native Android controller for an existing Sonos household on Wi-Fi. The first release candidate should discover rooms, show what is playing, control playback and volume, and group rooms without requiring a Sonos login in our app. Use the [macOS feature inventory](FEATURES.md) for parity decisions and the [capability matrix](CAPABILITY_MATRIX.md) for evidence about what has been tested on speakers.

**The Android SDK, JDK and Gradle are installed locally in `android/.toolchain/`.** Development happens in Codex. Android Studio and the emulator remain optional. Project dependencies are still needed to build the APK. GitHub Actions will not be used. Building an APK requires access to an Android build environment, such as a personal computer or a separately hosted machine. The test APK must be installed on the Android phone for live testing.

## Build sequence

| Phase | Deliverable | Exit criteria |
| --- | --- | --- |
| 0. Build and install | Add a Kotlin and Jetpack Compose project under `android/` in this repository. Commit the Gradle wrapper, pin the build toolchain, and provide commands for building and testing in the chosen environment. Propose Android 10 (API 29) as the minimum and use the current stable target SDK at implementation. | A clean Android build environment builds the app, runs lint and tests, and produces a downloadable APK. The APK launches on the target phone without any work-laptop setup. |
| 1. Connect and read | Discover rooms over SSDP. Support manual IP entry, remember a verified speaker, and resolve groups and coordinators. Show room names, current track, playback state, and volume. | The phone discovers the intended Sonos system and can connect by IP when discovery finds nothing. Permission denial, unreachable speakers, and leaving and rejoining Wi-Fi each produce a recoverable state. |
| 2. Control and group | Add play/pause, previous/next, seek where the source allows it, group and room volume, mute, and grouping. Refresh the visible room on resume, after writes, and periodically while the app is open. | Commands reach the selected group or room. External changes from the official app appear after refresh. Grouping and ungrouping two rooms refreshes topology and keeps the controls pointed at the correct coordinator. |
| 3. Expand parity | Add favorites and queue viewing first, then queue editing, basic EQ, and the sleep timer. Add playlists, radio, library browsing, alarms, scenes, and hardware-specific controls in small follow-up changes. | Each feature has a test against a simulated household and a live check on the relevant source or hardware. Compatibility claims list the Sonos generation and models actually tested. |
| 4. Play phone files | Use the Android document picker and serve the selected file over temporary LAN HTTP with byte ranges. Start with MP3. | The speaker plays and seeks in a picked file. Test backgrounding the app, stopping playback, and losing Wi-Fi. Record what happens to playback when the phone becomes unreachable. |

### Phone-audio experiment

Run this once Phase 1 can connect reliably if phone audio is a primary reason for building the app. Use `AudioPlaybackCapture` with user-approved `MediaProjection` and try a 16-bit stereo WAV stream to one speaker. Test a known capturable source first, then the apps the user actually wants. Record app and OS versions, whether sound reaches the speaker, startup delay, sustained playback, screen-lock behavior, and what happens when the user stops capture. Decide whether to ship based on those results. Universal audio capture, automatic phone-speaker muting, and uninterrupted locked-screen operation are outside the first release criteria. [Android playback capture](https://developer.android.com/media/platform/av-capture) · [MediaProjection lifecycle](https://developer.android.com/media/grow/media-projection)

## Implementation approach

- Port the behavior of the existing `SonosKit` discovery, SOAP, topology, and DIDL-Lite code into Kotlin. Reuse representative XML fixtures from the Swift tests. Keep Compose screens separate from command routing and network I/O so tests can use a simulated household.
- Treat topology and playback reads as the source of truth. Re-resolve the coordinator after a grouping change and refresh state after failed writes. Coalesce volume slider updates and ensure the last value is sent when the drag ends.
- Request local-network access where the Android version and target SDK require it. Keep cleartext Sonos traffic scoped to verified local speaker endpoints. Distinguish permission denial, no discovery results, and a reachable speaker that rejects commands. Sonos must expose UPnP for the local path. [Android local-network permissions](https://developer.android.com/privacy-and-security/local-network-permission) · [Android network security configuration](https://developer.android.com/privacy-and-security/security-config) · [Sonos connection settings](https://support.sonos.com/en-us/article/adjust-connection-security-settings)
- Start with SSDP, manual IP, and foreground refreshes. Consider mDNS if discovery testing shows a gap and GENA callbacks if foreground refreshes are insufficient. Keep S1 and S2 households distinct and verify older hardware before advertising S1 support. [Sonos guidance on separate S1 and S2 systems](https://support.sonos.com/en-us/article/set-up-separate-s1-and-s2-sonos-systems)
- Leave new speaker setup, music-service account linking, Trueplay calibration, cloud control, and Google Play publishing outside the first release. Add an in-app diagnostics view for the build revision and recent connection errors so a live failure can be reported without ADB. Omit household identifiers, media URLs, and local addresses from any shareable diagnostic summary by default.

## What runs where

| Level | When | Coverage |
| --- | --- | --- |
| Build, lint, and JVM tests | Before each review and phone candidate, in the chosen build environment | APK compilation, XML parsing, SOAP request/response behavior, room selection, command routing, source capabilities, timeout and error handling. Use a fake HTTP speaker for protocol integration tests. |
| Android emulator | Before phone candidates when an emulator is available in the chosen build environment | Launch and navigate the real app using a simulated household. Exercise room selection, Now Playing, play/pause, volume, grouping, and a simulated speaker failure. Retain failure reports and screenshots. |
| Phone on Sonos Wi-Fi | At the end of Phases 0–2 and when a later change needs live evidence | Validate installation, network permission, real discovery and manual IP, two-room grouping, external changes, and reconnection. Group and volume changes should be exercised on rooms chosen for testing. |
| Phone audio and hardware checks | Only when the relevant feature is being evaluated | Listen for delay and dropouts, check screen lock and capture revocation, and verify controls on supported setups such as a soundbar with bonded surrounds. |

An emulator exercises Android and the application workflow against fixtures. Use the physical phone for Wi-Fi discovery and speaker interoperability. [Android testing fundamentals](https://developer.android.com/training/testing/fundamentals) · [Build-managed devices](https://developer.android.com/studio/test/managed-devices) · [Emulator networking](https://developer.android.com/studio/run/emulator-networking-address)

## Test build delivery

1. Use the project-local JDK and Android SDK with Gradle to build and test. Android Studio and an emulator are optional. Project dependencies still need to be downloaded and the first APK build verified.
2. Build a selected revision and retain the APK, build number, commit, and test results. Use a dedicated internal-test application ID and a securely stored signing key. Keep the application ID and certificate stable and increment the version code so the next candidate can install over the previous one. [Android app signing](https://developer.android.com/studio/publish/app-signing)
3. Transfer each selected APK to the phone through an available, approved channel and install it if the phone allows that installation method. Use the app's diagnostics screen to report a failure with its build number. If the phone restricts APK installs, find an approved testing channel before live testing.
4. Optionally install Android Studio and the SDK on a personal or otherwise approved computer for local builds and emulation. Platform Tools alone can install an already-built APK and collect logs with ADB once the phone is authorized. [Android hardware deployment](https://developer.android.com/studio/run/device)

## First release decision

The first usable release is ready when build and automated checks pass in the selected environment, a second signed APK installs over the first, and the phone can discover or manually connect to the intended household, control playback and volume, group and ungroup two available rooms, reflect changes from the official app, and recover after Wi-Fi reconnects. Record the phone, Android version, firmware, models, and any coverage gaps. The first implementation milestone is an installable APK built in the selected environment. Product code, build setup, and phone deployment start after this planning phase.
