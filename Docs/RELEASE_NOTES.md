# SonosController v1.0.0

First public release of **SonosController**, a native macOS menu bar and desktop controller for local Sonos speakers with live Mac audio streaming over Wi-Fi.

## Highlights

- **Mac audio to Sonos over Wi-Fi**: Captures global Mac audio or selected running apps via macOS Core Audio Process Taps (`CATapDescription`) with no third-party virtual audio drivers, streaming 16-bit or 24-bit 48 kHz WAV over local HTTP.
- **Space-independent menu bar panel**: Opens directly beneath the menu bar icon over any Desktop Space or full-screen app without switching Spaces.
- **Live track metadata & artwork**: Resolves playing titles and cover/video artwork from Music, Spotify, VLC, MediaRemote, and browsers/PWAs (including YouTube and YouTube Music).
- **Full local Sonos UPnP control**: Multi-interface SSDP & Bonjour discovery, subnet scan, direct IP connect, GENA real-time events, playback transport, queue search and drag-reorder, local audio file HTTP `Range` playback, custom radio streams, room grouping, saved 1-click scenes, EQ, L/R balance, soundbar/Sub/Surround controls, TV Autoplay, alarms, sleep timers, and hardware device settings.

## Packages & Verification

- `SonosController-1.0.0-macos-arm64.zip` — Apple Silicon (`arm64`), ad-hoc signed, not notarized.
- `SonosController-1.0.0-macos-x86_64.zip` — Intel (`x86_64`), cross-compiled on Apple Silicon, ad-hoc signed, not notarized; runtime on physical Intel hardware is unverified.
- `SHA256SUMS.txt` — SHA-256 checksums for all release archives and metadata.

On first launch of a downloaded package, Gatekeeper may block unsigned/ad-hoc apps; Control-click `SonosController.app` and choose **Open**, or allow it in **System Settings → Privacy & Security**.
