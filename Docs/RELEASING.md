# Releasing

All verification, screenshot generation, packaging, and checksum creation run locally on macOS.

## Checklist

1. Update `VERSION` (SemVer `MAJOR.MINOR.PATCH`), increment `BUILD_NUMBER`, and finalize `CHANGELOG.md` and `Docs/NEXT_RELEASE_NOTES.md`. The Android app has its own `versionName` and `versionCode` in `android/app/build.gradle.kts`; update them separately when appropriate.
2. Ensure `git status` is clean so `BUILD_INFO.txt` records `source_state=clean`.
3. Set the four release signing environment variables described in [the Android guide](../android/README.md). Keep the upload key and credentials backed up securely. Then run:

```sh
./scripts/prepare-release.sh
```

This runs the macOS tests and screenshot renderer, Android release build, lint and unit tests, packages both macOS architectures and the signed Android release APK, Android App Bundle (AAB), and R8 mapping file, writes `BUILD_INFO.txt`, and verifies `SHA256SUMS.txt` under `PrivateAssets/<version>/release/`. It requires a JDK and Android SDK; project-local installations under `android/.toolchain/` are used automatically when the corresponding environment variables are unset. Otherwise set `JAVA_HOME` and `ANDROID_HOME` before running it. The repository version in the APK filename identifies the release bundle, not the Android app's separate version.

The APK and AAB are signed with the supplied upload key. Keep that key and its credentials safe: builds signed with different keys cannot update an existing direct-install APK. With Play App Signing, Google signs distributed apps and the upload key authenticates uploads. A signed build alone does not establish production readiness; complete Play policy, privacy, and real-device testing before publishing. The existing v1.0.0 release remains macOS-only.
4. Tag and publish:

```sh
version="$(<VERSION)"
git tag -a "v${version}" -m "SonosController ${version}"
git push origin "v${version}"
gh release create "v${version}" \
  "PrivateAssets/${version}/release/SonosController-${version}-macos-arm64.zip" \
  "PrivateAssets/${version}/release/SonosController-${version}-macos-x86_64.zip" \
  "PrivateAssets/${version}/release/SonosController-${version}-android.apk" \
  "PrivateAssets/${version}/release/SonosController-${version}-android.aab" \
  "PrivateAssets/${version}/release/android-mapping.txt" \
  "PrivateAssets/${version}/release/RELEASE_NOTES.md" \
  "PrivateAssets/${version}/release/BUILD_INFO.txt" \
  "PrivateAssets/${version}/release/SHA256SUMS.txt" \
  --title "SonosController v${version}" \
  --notes-file Docs/NEXT_RELEASE_NOTES.md
```
