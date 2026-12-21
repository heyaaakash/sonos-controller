#!/bin/zsh
set -euo pipefail

cd "${0:A:h}/.."
source ./scripts/dist-paths.sh
[[ $# == 0 ]] || { echo "Usage: $0" >&2; exit 1; }
for name in SONOS_ANDROID_KEYSTORE SONOS_ANDROID_STORE_PASSWORD SONOS_ANDROID_KEY_ALIAS SONOS_ANDROID_KEY_PASSWORD; do
  [[ -n "${(P)name:-}" ]] || { echo "Missing Android release signing variable: $name" >&2; exit 1; }
done

./scripts/test.sh
./scripts/screenshots.sh

# Build both the sideloadable APK and the Play upload bundle with the supplied upload key.
if [[ -d "$PWD/android/.toolchain/java/Contents/Home" && -z "${JAVA_HOME:-}" ]]; then
  export JAVA_HOME="$PWD/android/.toolchain/java/Contents/Home"
fi
if [[ -d "$PWD/android/.toolchain/sdk" && -z "${ANDROID_HOME:-}" ]]; then
  export ANDROID_HOME="$PWD/android/.toolchain/sdk"
fi
if [[ -d "$PWD/android/.toolchain/gradle-home" && -z "${GRADLE_USER_HOME:-}" ]]; then
  export GRADLE_USER_HOME="$PWD/android/.toolchain/gradle-home"
fi
android_gradle="$PWD/android/gradlew"
if [[ -x "$PWD/android/.toolchain/gradle-9.3.1/bin/gradle" ]]; then
  android_gradle="$PWD/android/.toolchain/gradle-9.3.1/bin/gradle"
fi
(cd android && "$android_gradle" assembleRelease bundleRelease lintRelease testDebugUnitTest)

host_arch="$(uname -m)"
[[ "$host_arch" == arm64 || "$host_arch" == x86_64 ]] || { echo "Unsupported host architecture" >&2; exit 1; }
other_arch=x86_64
[[ "$host_arch" != x86_64 ]] || other_arch=arm64

for arch in "$other_arch" "$host_arch"; do
  SONOS_ARCH="$arch" ./scripts/package.sh
done

stage="$(mktemp -d "${TMPDIR:-/private/tmp}/sonos-release.XXXXXX")"
trap 'rm -rf -- "$stage"' EXIT

for arch in arm64 x86_64; do
  cp "$packages_dir/SonosController-${version}-macos-${arch}.zip" "$stage/"
done
cp android/app/build/outputs/apk/release/app-release.apk "$stage/SonosController-${version}-android.apk"
cp android/app/build/outputs/bundle/release/app-release.aab "$stage/SonosController-${version}-android.aab"
cp android/app/build/outputs/mapping/release/mapping.txt "$stage/android-mapping.txt"
cp Docs/NEXT_RELEASE_NOTES.md "$stage/RELEASE_NOTES.md"

source_state=clean
[[ -z "$(git status --porcelain 2>/dev/null || true)" ]] || source_state=dirty
commit_sha="$(git rev-parse HEAD 2>/dev/null || echo uncommitted)"

{
  echo "version=$version"
  echo "build=$(<BUILD_NUMBER)"
  echo "source_commit=$commit_sha"
  echo "source_state=$source_state"
  echo "built_at_utc=$(date -u +%Y-%m-%dT%H:%M:%SZ)"
  echo "host_arch=$host_arch"
  echo "macos=$(sw_vers -productVersion)"
  swift --version
  echo "Signing: ad-hoc, not notarized. Cross-compiled x86_64 binary unverified on physical Intel hardware."
  echo "Android: release APK and AAB signed with the supplied upload key; validate on physical devices before release."
} > "$stage/BUILD_INFO.txt"

(cd "$stage"; shasum -a 256 SonosController-*.zip SonosController-*-android.apk SonosController-*-android.aab android-mapping.txt RELEASE_NOTES.md BUILD_INFO.txt > SHA256SUMS.txt; shasum -a 256 -c SHA256SUMS.txt)

mkdir -p "$version_dir"
rm -rf -- "$release_dir"
mv "$stage" "$release_dir"
echo "Prepared $release_dir ($source_state source). No tag or GitHub release created."
