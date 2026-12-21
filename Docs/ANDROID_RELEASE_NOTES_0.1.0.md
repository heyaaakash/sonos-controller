# Android v0.1.0 preview

This is the first public preview of the unofficial SonosController Android app. It is separate from the existing macOS v1.0.0 release and is not available on Google Play.

## What's included

- Discover compatible Sonos speakers on local Wi-Fi or connect by IP.
- View Now Playing, control playback and group volume, group rooms, and browse available Favorites and the queue.
- Stream capturable phone audio to a speaker with Android's permission. The phone remains the audio source, and some apps block capture. The app lowers phone media volume while streaming and attempts to restore it afterward.
- Use optional notification access for controls of a phone media app. Android determines which media session receives background media and volume-key events.

## Installation and limitations

Download `SonosController-android-0.1.0.apk` and install it on Android 10 or newer. Allow installation from your chosen source when prompted. This APK is signed with the release key; uninstalling an earlier debug-key build may be necessary and can delete its data.

This is an early preview. The signed, optimized build has passed the build, lint, unit tests and APK signature verification, but needs testing across physical phones, Android versions and Sonos hardware. Features vary by hardware and service. The phone-audio stream is unencrypted and unauthenticated on the local network; other devices on the network may be able to access it. Use only on a trusted network. Read the [privacy guide](https://github.com/heyaaakash/sonos-controller/blob/main/Docs/PRIVACY.md).

Use `SHA256SUMS-android-0.1.0.txt` to verify the download. Report problems with device and app versions at the repository's issue tracker; redact private network information.
