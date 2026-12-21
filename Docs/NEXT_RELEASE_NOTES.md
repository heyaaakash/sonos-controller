# SonosController — next release draft

This release combines the macOS controller with an **Android app**. Finalize these notes and verify the artifacts before publishing a release.

## Android preview

- Discover compatible speakers or connect by IP, view Now Playing, and control playback and volume.
- Group rooms and browse available Favorites and the queue, subject to hardware and service support.
- Stream capturable phone audio after granting Android permission. The phone remains the audio source and some apps block capture.
- The Android APK and AAB are signed with the release upload key. Complete device testing and Play Store checks before publication.

## macOS

The release includes Apple Silicon and Intel archives. They are ad-hoc signed and not notarized; the Intel binary is cross-compiled and has not been verified on physical Intel hardware.

## Verification

`SHA256SUMS.txt` contains checksums for the macOS archives, Android APK and AAB, R8 mapping file, release notes, and build information.
