<p align="center">
  <img src="Resources/AppIcon.png" alt="SonosController app icon" width="104">
</p>

<h1 align="center">SonosController for macOS</h1>

<p align="center">Control local Sonos speakers and stream Mac audio over Wi-Fi from your menu bar.</p>

<p align="center">
  <a href="#get-sonoscontroller"><strong>Get SonosController</strong></a>
  · <a href="Docs/SETUP.md">Connect Sonos</a>
  · <a href="Docs/CAPABILITY_MATRIX.md">Compatibility</a>
  · <a href="#build-from-source">Build from source</a>
</p>

<p align="center">
  <a href="screenshots/menubar-dark.png"><img src="screenshots/menubar-dark.png" alt="SonosController menu bar panel in dark appearance with live Mac audio streaming, track metadata, and volume slider" width="320"></a>
  &nbsp;
  <a href="screenshots/menubar-light.png"><img src="screenshots/menubar-light.png" alt="SonosController menu bar panel in light appearance" width="320"></a>
</p>

<p align="center"><sub>Native SwiftUI views rendered from app source with fictional rooms, album art, and stream metadata. These images do not depict a live household network.</sub></p>

An unofficial native Swift app for macOS. SonosController talks directly to Sonos speakers over your local Wi-Fi using UPnP, SOAP, SSDP, Bonjour, and GENA events on port 1400, with no cloud account or third-party virtual audio driver.

## What it does

| Stream Mac audio | Control playback and rooms | Tune sound and schedules |
| --- | --- | --- |
| Capture all Mac audio or selected apps with Core Audio Process Taps (`CATapDescription`) and stream 16-bit or 24-bit 48 kHz WAV over local HTTP. | Play, pause, skip, seek, shuffle, repeat, crossfade, group or split rooms, switch Line-In and TV inputs, and save 1-click room presets. | Adjust Bass, Treble, L/R Balance, Loudness, Trueplay, Night Sound, Speech Enhancement, Sub and Surround gains, sleep timers, and alarms. |

When Mac audio streaming starts, SonosController optionally mutes your Mac built-in speakers via `.mutedWhenTapped` and restores them automatically when streaming stops or the app quits. It reads active track titles and artwork from Music, Spotify, VLC, Safari, Chrome, Brave, Arc, and Edge, including YouTube and YouTube Music browser tabs and PWAs.

You can also browse Sonos Favorites, Playlists, Radio, and local Music Libraries, add custom internet radio stream URLs, or drag MP3, FLAC, WAV, M4A, and AAC files onto the window to play over HTTP `Range` streaming. See the [feature guide](Docs/FEATURES.md) and [capability matrix](Docs/CAPABILITY_MATRIX.md) for verified coverage and limits.

<p align="center">
  <a href="screenshots/full-nowplaying-dark.png"><img src="screenshots/full-nowplaying-dark.png" alt="SonosController desktop window showing Now Playing artwork, live Mac audio meter, and transport bar" width="760"></a>
</p>

<p align="center"><sub>Desktop controller window in dark appearance with Now Playing, queue count, and room selector. Fictional sample data.</sub></p>

<details>
<summary>More screenshots: Light mode, Rooms & Scenes, Mac Audio, Sound & EQ, and Browse</summary>

| Now Playing (Light) | Rooms, Grouping & Scenes |
| --- | --- |
| <img src="screenshots/full-nowplaying-light.png" alt="Desktop Now Playing view in light appearance" width="420"> | <img src="screenshots/full-rooms-dark.png" alt="Rooms, speaker grouping, and saved scenes" width="420"> |

| Mac Audio Capture | Sound, EQ & Home Theater |
| --- | --- |
| <img src="screenshots/full-macaudio-dark.png" alt="Mac Audio capture scope and stream options" width="420"> | <img src="screenshots/full-eq-dark.png" alt="Bass, treble, balance, and home theater controls" width="420"> |

| Browse, Local Files & Custom Radio |
| --- |
| <img src="screenshots/full-browse-dark.png" alt="Favorites, custom radio stations, and local file playback" width="520"> |

All previews use fictional sample data. See [screenshots/README.md](screenshots/README.md) to regenerate them.

</details>

## Get SonosController

Download **[SonosController v1.0.0](https://github.com/heyaaakash/sonos-controller/releases/tag/v1.0.0)**:

| Apple Silicon | Intel | Verification |
| --- | --- | --- |
| [arm64 ZIP](https://github.com/heyaaakash/sonos-controller/releases/download/v1.0.0/SonosController-1.0.0-macos-arm64.zip) | [x86_64 ZIP](https://github.com/heyaaakash/sonos-controller/releases/download/v1.0.0/SonosController-1.0.0-macos-x86_64.zip) | [SHA-256 checksums](https://github.com/heyaaakash/sonos-controller/releases/download/v1.0.0/SHA256SUMS.txt) |

Unzip the archive and move `SonosController.app` to Applications. The Intel binary is cross-compiled; runtime on physical Intel Macs is unverified.

These builds are **ad-hoc signed and not notarized**. Gatekeeper may block first launch from Downloads; [Apple explains how to allow an app from an unidentified developer](https://support.apple.com/guide/mac-help/open-a-mac-app-from-an-unknown-developer-mh40616/mac). Only run builds you compiled or trust.

## Requirements and compatibility

| Requirement | Current status |
| --- | --- |
| macOS | Deployment target is macOS 14.4+. Built and tested locally on macOS 27.2.1; minimum-version installation on macOS 14.4 needs separate testing. |
| Mac architecture | Apple Silicon checked locally; arm64 and x86_64 packages built locally. Intel binary is cross-compiled and untested on Intel hardware. |
| Sonos hardware | Works over local Wi-Fi with Sonos S1 and S2 players exposing UPnP on TCP port 1400. Multi-room, soundbar, Sub, Surround, and Line-In controls vary by hardware model. |
| Permissions | Requires Local Network access for speaker discovery and SOAP control, System Audio Recording for Mac audio streaming, and optional Automation access to read track metadata from players or browsers. |
| Source builds | Swift 6 or later with Xcode or Apple Command Line Tools (`MacOSX26.5.sdk` or Xcode toolchain). |

## Setup and shortcuts

1. Launch `SonosController.app` and click the speaker icon in your menu bar.
2. Allow **Local Network** access when macOS prompts. If multicast discovery is blocked by your router, open **Rooms & Scenes** (or click **Scan Local Wi-Fi Subnet** in the menu bar) to scan or enter a speaker IP directly.
3. Click **Stream** to route Mac audio to the selected room and grant **System Audio Recording** permission when prompted.

Follow the [setup and troubleshooting guide](Docs/SETUP.md) for router multicast settings, Automation prompts, and Space behavior.

| Shortcut (in Full Controller) | Action |
| --- | --- |
| Space | Play or pause when not typing |
| ⌘← / ⌘→ | Previous or next track |
| ⌘↑ / ⌘↓ | Adjust active group volume by 4% |
| ⌘1 to ⌘8 | Switch sidebar sections |
| Escape | Close the menu bar panel |

## Build from source

```sh
git clone https://github.com/heyaaakash/sonos-controller.git
cd sonos-controller
./scripts/test.sh
./scripts/build-app.sh
open "PrivateAssets/$(cat VERSION)/apps/$(uname -m)/SonosController.app"
```

Quit any running copy before launching a rebuilt app. `./scripts/package.sh` produces an architecture ZIP and SHA-256 checksum in `PrivateAssets/<version>/packages/`. `./scripts/prepare-release.sh` runs unit tests, regenerates screenshots, packages both architectures, and writes checksums in `PrivateAssets/<version>/release/`. See [development](Docs/DEVELOPMENT.md) and [releasing](Docs/RELEASING.md).

## Privacy, support, and license

SonosController communicates strictly on your local Wi-Fi network with your Sonos speakers (plus optional YouTube oEmbed thumbnail lookups when streaming YouTube browser tabs). It stores saved speaker IPs, saved room scenes, and custom radio URLs in `UserDefaults`, and collects zero analytics or telemetry. See [privacy](Docs/PRIVACY.md).

Report bugs through [Issues](https://github.com/heyaaakash/sonos-controller/issues/new/choose) with your app version, macOS version, speaker model, and redacted diagnostics from **Device & Diagnostics**. Check [SECURITY.md](SECURITY.md) before reporting a security issue. Contributions follow [CONTRIBUTING.md](CONTRIBUTING.md).

Source code is [MIT licensed](LICENSE). See [attributions](Docs/ATTRIBUTIONS.md). Sonos and product names belong to their respective owners.

Copyright © 2026 Aakash Rohilla.
