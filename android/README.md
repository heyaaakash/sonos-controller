# Android controller (experimental)

[Download the signed Android v0.1.0 preview APK](https://github.com/heyaaakash/sonos-controller/releases/download/android-v0.1.0/SonosController-android-0.1.0.apk) · [Release notes and checksum](https://github.com/heyaaakash/sonos-controller/releases/tag/android-v0.1.0)

The Android app discovers local Sonos speakers and provides a Now Playing screen, playback and group volume controls, room grouping, Sonos Favorites, and queue playback. Phone-audio streaming uses Android playback capture and requires the user's permission. Source apps can restrict capture. Favorites without a playable URI are displayed as unavailable.

Background volume keys and lock-screen controls use an Android media session. Android selects which session receives these events, so behavior can vary when another app is active. Grouping, Favorites, and streaming compatibility depend on the Sonos hardware and service. The emulator tests use simulated speakers and do not replace live testing.

The app requires Android 10 (API 29) or later. The checked-in app version is 0.1.0. It is not currently published on Google Play. The signed preview APK needs broader physical-device testing. A debug build uses a different signing key and may need to be uninstalled first, which can delete app data. Phone audio is streamed over unauthenticated local HTTP; use a trusted network. See [privacy](../Docs/PRIVACY.md).

The project-local JDK, Android SDK, emulator, and Gradle can be installed under `android/.toolchain/` and are excluded from version control. To build with the installed toolchain from the `android/` directory:

```sh
export JAVA_HOME="$PWD/.toolchain/java/Contents/Home"
export ANDROID_HOME="$PWD/.toolchain/sdk"
export GRADLE_USER_HOME="$PWD/.toolchain/gradle-home"
.toolchain/gradle-9.3.1/bin/gradle assembleDebug lintDebug testDebugUnitTest
```

The debug APK is written to `app/build/outputs/apk/debug/app-debug.apk`. Alternatively, `./gradlew` pins Gradle and verifies the distribution checksum, downloading it on first use. Android instrumented tests are in `app/src/androidTest` and require a connected Android device or emulator.

## Signed release build

Set `SONOS_ANDROID_KEYSTORE` to the absolute path of your upload keystore, and set `SONOS_ANDROID_STORE_PASSWORD`, `SONOS_ANDROID_KEY_ALIAS`, and `SONOS_ANDROID_KEY_PASSWORD` securely in your environment. Do not commit these values. On the machine where the initial key was created, `source .signing/release.env` loads the locally stored credentials; `.signing/` is excluded from git. Back up both files securely in a location independent of this computer. Anyone with both can sign releases, and a lost key may prevent future updates or require a Play upload-key reset.

```sh
# From android/, after configuring JAVA_HOME, ANDROID_HOME and GRADLE_USER_HOME:
source .signing/release.env
.toolchain/gradle-9.3.1/bin/gradle assembleRelease bundleRelease lintRelease testDebugUnitTest
```

The signed APK is at `app/build/outputs/apk/release/app-release.apk`; the Play upload bundle is at `app/build/outputs/bundle/release/app-release.aab`. Keep `app/build/outputs/mapping/release/mapping.txt` for deobfuscating crash reports. Builds without signing variables are unsigned; partially configured credentials fail the build. The release targets Android 16 (API 36), uses shrinking, and still requires physical-device testing, privacy disclosures, and Play Console review before publication. See [release instructions](../Docs/RELEASING.md).
