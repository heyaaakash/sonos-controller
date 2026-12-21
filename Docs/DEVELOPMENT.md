# Development

## macOS requirements

- macOS 14.4+
- Swift 6 toolchain (Xcode or Apple Command Line Tools; scripts automatically select `/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk` when Xcode.app is absent so `@State` compiles without `SwiftUIMacros`).

Android development requires a JDK and Android SDK; Android Studio is optional. See [Android development](../android/README.md) for setup and commands.

## Project layout

- `android/`: Experimental Kotlin/Jetpack Compose Android app, Gradle wrapper, and Android tests. See [Android development](../android/README.md).
- `Sources/SonosKit/`: UPnP/SOAP/GENA protocol client, SSDP/Bonjour discovery, Core Audio process tap capturer, local HTTP WAV & file server, `MacMediaMetadataFetcher`, and `SonosController` state coordinator.
- `Sources/SonosControllerApp/`: AppKit `NSStatusItem` + non-activating `NSPopover`/`NSPanel` host, `FullControllerView`, `MenuBarPopoverView`, and section views.
- `Tests/SonosKitTests/`: Swift Testing unit tests covering SOAP envelopes, topology XML, DIDL-Lite parsing, alarms, WAV headers, PCM encoding, stereo balance mapping, MIME types, and YouTube helpers.
- `Tests/ScreenshotRenderer/`: Standalone SwiftUI renderer generating dark and light documentation screenshots from fictional sample data.
- `scripts/`: Build, test, icon generation, screenshot rendering, packaging, and release preparation scripts.

## macOS commands

```sh
# Run unit tests
./scripts/test.sh

# Render screenshots into screenshots/
./scripts/screenshots.sh

# Build signed app bundle for host architecture
./scripts/build-app.sh

# Run full verification (tests, screenshots, package)
./scripts/verify.sh
```

## Generated output layout

Generated binaries and release artifacts are stored outside git under `PrivateAssets/<version>/` (or `$SONOS_OUTPUT_ROOT`):

- `PrivateAssets/<version>/apps/<arch>/SonosController.app`
- `PrivateAssets/<version>/packages/SonosController-<version>-macos-<arch>.zip`
- `PrivateAssets/<version>/release/` (both macOS architecture ZIPs, a signed Android APK and App Bundle, R8 mapping file, `RELEASE_NOTES.md`, `BUILD_INFO.txt`, and `SHA256SUMS.txt`)

`./scripts/build-app.sh` also copies the host-architecture app bundle to `build/SonosController.app` for convenience. Both `PrivateAssets/` and `build/` are listed in `.gitignore`.
