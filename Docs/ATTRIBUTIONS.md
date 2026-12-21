# Attributions

The macOS app uses zero third-party Swift package dependencies and links only Apple system frameworks (`SwiftUI`, `AppKit`, `CoreAudio`, `AudioToolbox`, `AVFoundation`, `Network`, `MediaPlayer`, `ServiceManagement`, `UniformTypeIdentifiers`).

The Android app uses AndroidX, Jetpack Compose and Material 3 dependencies listed in [android/app/build.gradle.kts](../android/app/build.gradle.kts); their respective licenses apply.

- Local Sonos UPnP protocol endpoints (`AVTransport`, `RenderingControl`, `GroupRenderingControl`, `ZoneGroupTopology`, `DeviceProperties`, `ContentDirectory`, `AlarmClock`, `AudioIn`, `Queue`) follow documented Sonos UPnP service schemas on TCP port 1400.
- App icon and menu bar glyphs use Apple SF Symbols (`hifispeaker.2.fill`, `hifispeaker.fill`).
- Sonos and Sonos product names are trademarks of Sonos, Inc. This project is independent and not affiliated with or endorsed by Sonos, Inc.
