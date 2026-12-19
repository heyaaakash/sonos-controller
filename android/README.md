# Android controller

The Android app discovers local Sonos speakers and provides a Now Playing screen, playback and group volume controls, room grouping, Sonos Favorites, and queue playback. Phone-audio streaming uses Android playback capture and requires the user's permission. Source apps can restrict capture. Favorites without a playable URI are displayed as unavailable.

Background volume keys and lock-screen controls use an Android media session. Android selects which session receives these events, so behavior can vary when another app is active. Grouping, Favorites, and streaming compatibility depend on the Sonos hardware and service. The emulator tests use simulated speakers and do not replace live testing.

The project-local JDK, Android SDK, emulator, and Gradle are under `android/.toolchain/` and are excluded from version control. To build with the installed toolchain from the `android/` directory:

```sh
export JAVA_HOME="$PWD/.toolchain/java/Contents/Home"
export ANDROID_HOME="$PWD/.toolchain/sdk"
export GRADLE_USER_HOME="$PWD/.toolchain/gradle-home"
.toolchain/gradle-9.3.1/bin/gradle assembleDebug lintDebug testDebugUnitTest
```

The debug APK is written to `app/build/outputs/apk/debug/app-debug.apk`. The included Gradle wrapper pins Gradle and verifies the distribution checksum. Android instrumented tests are in `app/src/androidTest` and require a connected Android device or emulator.
