#!/bin/zsh
set -euo pipefail

cd "${0:A:h}/.."
source ./scripts/dist-paths.sh
./scripts/build-app.sh

arch_check="$(lipo -archs "${app}/Contents/MacOS/SonosController")"
[[ "$arch_check" == arm64 || "$arch_check" == x86_64 ]] || { echo "Expected single architecture, got: $arch_check" >&2; exit 1; }

name="SonosController-${version}-macos-${arch_check}.zip"
mkdir -p "$packages_dir"
archive="${packages_dir}/${name}"
rm -f "$archive"
ditto -c -k --keepParent --norsrc "$app" "$archive"

check_dir="$(mktemp -d "${TMPDIR:-/private/tmp}/sonos-package.XXXXXX")"
trap 'rm -rf -- "$check_dir"' EXIT
ditto -x -k "$archive" "$check_dir"

codesign --verify --strict --verbose=2 "${check_dir}/SonosController.app"
plutil -lint "${check_dir}/SonosController.app/Contents/Info.plist"
[[ "$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "${check_dir}/SonosController.app/Contents/Info.plist")" == "$version" ]]
[[ "$(/usr/libexec/PlistBuddy -c 'Print CFBundleVersion' "${check_dir}/SonosController.app/Contents/Info.plist")" == "$(<BUILD_NUMBER)" ]]
cmp "$app/Contents/MacOS/SonosController" "${check_dir}/SonosController.app/Contents/MacOS/SonosController"
cmp LICENSE "${check_dir}/SonosController.app/Contents/Resources/LICENSE.txt"

expected="Contents/Info.plist Contents/MacOS/SonosController Contents/Resources/SonosController.icns Contents/Resources/LICENSE.txt Contents/_CodeSignature/CodeResources"
for file in "${check_dir}/SonosController.app"/**/*(.DN); do
  relative="${file#${check_dir}/SonosController.app/}"
  [[ " $expected " == *" $relative "* ]] || { echo "Unexpected package file: $relative" >&2; exit 1; }
done

(cd "$packages_dir"; shasum -a 256 "$name" > "${name}.sha256"; shasum -a 256 -c "${name}.sha256")
echo "Packaged ${archive} (ad-hoc signed; not notarized)"
