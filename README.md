<p align="center"><img src="Resources/AppIcon.png" alt="SonosController icon" width="104"></p>
<h1 align="center">SonosController</h1>
<p align="center">Unofficial Sonos controls and local audio streaming for macOS and Android.</p>
<p align="center"><a href="#downloads"><strong>Download</strong></a> · <a href="#features">Features</a> · <a href="#getting-started">Getting started</a> · <a href="#build-from-source">Build from source</a> · <a href="Docs/PRIVACY.md">Privacy</a></p>

SonosController provides two native apps for compatible Sonos speakers on your local network: a SwiftUI macOS menu bar and desktop controller, and a Kotlin/Jetpack Compose Android controller. Their capabilities differ; the Android app is an **early preview** and needs broader device testing. Neither app is affiliated with or endorsed by Sonos.

## Downloads

| Platform | Download | Requirements and status |
| --- | --- | --- |
| **Android** | **[Download Android APK (v0.1.0 preview)](https://github.com/heyaaakash/sonos-controller/releases/download/android-v0.1.0/SonosController-android-0.1.0.apk)** · [Release notes and checksum](https://github.com/heyaaakash/sonos-controller/releases/tag/android-v0.1.0) | Android 10 or newer; signed APK for direct installation. Experimental, not published on Google Play. |
| **macOS — Apple Silicon** | [Download arm64 ZIP (v1.0.0)](https://github.com/heyaaakash/sonos-controller/releases/download/v1.0.0/SonosController-1.0.0-macos-arm64.zip) | macOS 14.4 or newer; the minimum OS version needs separate testing. |
| **macOS — Intel** | [Download x86_64 ZIP (v1.0.0)](https://github.com/heyaaakash/sonos-controller/releases/download/v1.0.0/SonosController-1.0.0-macos-x86_64.zip) | Cross-compiled; not tested on physical Intel hardware. |

[All releases](https://github.com/heyaaakash/sonos-controller/releases) · [macOS checksums](https://github.com/heyaaakash/sonos-controller/releases/download/v1.0.0/SHA256SUMS.txt)

The Mac builds are ad-hoc signed and **not notarized**; macOS may block first launch. See [Apple's instructions for opening an app from an unidentified developer](https://support.apple.com/guide/mac-help/open-a-mac-app-from-an-unknown-developer-mh40616/mac). The Android APK is signed with this project's release key. A previous debug build uses a different key and may need to be uninstalled before installing it, which can delete app data. Android may ask you to allow installation from the source used to open the APK.

## Screenshots

| macOS | Android |
| --- | --- |
| <img src="screenshots/menubar-dark.png" alt="macOS menu bar controller with playback and volume controls" width="360"> | <img src="screenshots/android-now-playing.png" alt="Android Now Playing screen with sample track and speaker controls" width="220"> |

<p><sub>macOS preview rendered from app views; Android preview captured in an emulator with a simulated speaker. Both use fictional sample data.</sub></p>

<details><summary>More macOS screenshots</summary>

| Now Playing | Rooms and scenes |
| --- | --- |
| <img src="screenshots/full-nowplaying-dark.png" alt="macOS Now Playing view" width="420"> | <img src="screenshots/full-rooms-dark.png" alt="macOS rooms and grouping view" width="420"> |

See [all documentation screenshots](screenshots/README.md).
</details>

## Features

| Feature | macOS | Android preview |
| --- | --- | --- |
| Find and control speakers | Discovery, manual IP, playback and volume | Discovery, manual IP, playback and group volume |
| Now Playing | Track information and artwork, progress and transport | Track information and artwork, transport controls |
| Rooms | Grouping, saved scenes and inputs | Grouping and room selection |
| Browse | Favorites, playlists, radio, libraries and local files | Available Favorites and queue playback |
| Stream device audio | System or selected-app audio over local Wi-Fi | Capturable phone audio over local Wi-Fi |
| Additional controls | EQ, home theater, alarms, sleep timer and diagnostics; varies by hardware | On-screen volume and Android media-session controls; behavior varies by device |

Phone audio capture requires Android's screen-sharing and audio permissions. Some apps block capture, and the phone remains the audio source while streaming; this is **not independent, direct casting**. The app lowers phone media volume when the stream starts and attempts to restore it when the stream ends. Android decides which media session receives background media and volume-key events. See the [feature guide](Docs/FEATURES.md) and [capability matrix](Docs/CAPABILITY_MATRIX.md) for platform differences and testing limits.

## Getting started

### Android

1. Download and install the [signed APK](https://github.com/heyaaakash/sonos-controller/releases/download/android-v0.1.0/SonosController-android-0.1.0.apk). Connect your phone and Sonos speaker to the same Wi-Fi network.
2. Open the app and select a discovered speaker. If discovery fails, enter the speaker's IP address.
3. Use the playback and volume controls. To stream phone audio, start **Phone audio** and approve the Android capture prompts. Allow notification access if you want to control another phone media app from the controller.
4. Stop phone audio when finished. Some apps or devices may restrict capture, background controls or playback.

### macOS

1. Download the ZIP for your Mac, extract it and move `SonosController.app` to Applications.
2. Open the app and allow Local Network access. Choose your speaker from the menu bar; use manual IP entry or subnet scanning if discovery fails.
3. Select **Stream** and grant System Audio Recording permission to send Mac audio. Optional Automation permissions provide track metadata from supported players and browsers.

See [setup and troubleshooting](Docs/SETUP.md) for both platforms. Speakers must be reachable on the local network and expose the services used by the controller; support varies by Sonos model and configuration.

## Privacy and security

Both apps communicate with speakers on the local network and can retrieve artwork from external providers. Device-audio streaming uses **unencrypted local HTTP**, and the Android stream is not authenticated: other devices on the same network may be able to access it. Use a trusted network. Android notification access is optional but gives the app broad access to notifications for phone media controls. Read [privacy](Docs/PRIVACY.md) and [security](SECURITY.md) before use.

## Build from source

```sh
git clone https://github.com/heyaaakash/sonos-controller.git
cd sonos-controller
```

**macOS:** Install a Swift 6 toolchain and Xcode or Apple Command Line Tools, then run `./scripts/test.sh` and `./scripts/build-app.sh`. Open the resulting app under `PrivateAssets/<version>/apps/<architecture>/`. See [development](Docs/DEVELOPMENT.md).

**Android:** Install a JDK and Android SDK, configure `JAVA_HOME` and `ANDROID_HOME`, then run `cd android && ./gradlew assembleDebug lintDebug testDebugUnitTest`. See the [Android build guide](android/README.md) for the project-local toolchain, release signing and tests. Android Studio is optional. No GitHub Actions are used.

The local [release procedure](Docs/RELEASING.md) describes packaging and signing. Release artifacts and private signing keys are excluded from Git; downloadable binaries are attached to GitHub Releases.

## Support and license

[Report a bug](https://github.com/heyaaakash/sonos-controller/issues/new/choose) with the app and OS versions, device and speaker models, steps to reproduce, and redacted diagnostics. Remove private IPs, URLs, speaker identifiers and filenames. See [CONTRIBUTING.md](CONTRIBUTING.md), [SECURITY.md](SECURITY.md), and [attributions](Docs/ATTRIBUTIONS.md).

MIT licensed — see [LICENSE](LICENSE). Sonos and product names belong to their respective owners. Copyright © 2026 Aakash Rohilla.
