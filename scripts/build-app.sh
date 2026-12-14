#!/bin/zsh
set -euo pipefail

cd "${0:A:h}/.."
source ./scripts/dist-paths.sh
build_number="$(<BUILD_NUMBER)"
[[ "$build_number" =~ ^[0-9]+$ ]] || { echo "Invalid BUILD_NUMBER" >&2; exit 1; }

if [[ -z "${SDKROOT:-}" && -d /Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk && ! -d /Applications/Xcode.app ]]; then
  export SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk
fi

if [[ ! -f Resources/SonosController.icns ]]; then
  ./scripts/build-icon.sh
fi

echo "Building release binary (${architecture})..."
swift build -c release --arch "${architecture}"

BIN_PATH="$(swift build -c release --arch "${architecture}" --show-bin-path)/SonosControllerApp"
if [[ ! -x "${BIN_PATH}" ]]; then
  echo "Error: compiled binary not found at ${BIN_PATH}" >&2
  exit 1
fi

CONTENTS_DIR="${app}/Contents"
MACOS_DIR="${CONTENTS_DIR}/MacOS"
RESOURCES_DIR="${CONTENTS_DIR}/Resources"

rm -rf "${app}"
mkdir -p "${MACOS_DIR}" "${RESOURCES_DIR}"

cp "${BIN_PATH}" "${MACOS_DIR}/SonosController"
chmod +x "${MACOS_DIR}/SonosController"
cp "Resources/SonosController.icns" "${RESOURCES_DIR}/SonosController.icns"
cp "LICENSE" "${RESOURCES_DIR}/LICENSE.txt"

cat > "${CONTENTS_DIR}/Info.plist" << PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleExecutable</key>
    <string>SonosController</string>
    <key>CFBundleIconFile</key>
    <string>SonosController</string>
    <key>CFBundleIdentifier</key>
    <string>com.aakashrohilla.SonosController</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>SonosController</string>
    <key>CFBundleDisplayName</key>
    <string>SonosController</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>${version}</string>
    <key>CFBundleVersion</key>
    <string>${build_number}</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.4</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSAudioCaptureUsageDescription</key>
    <string>SonosController captures Mac system or per-app audio so it can stream it over your local Wi-Fi network to Sonos speakers.</string>
    <key>NSLocalNetworkUsageDescription</key>
    <string>SonosController discovers and communicates with Sonos speakers directly over your local Wi-Fi network.</string>
    <key>NSAppleEventsUsageDescription</key>
    <string>SonosController reads active song and video titles and artwork from Music, Spotify, VLC, and browsers while streaming to Sonos.</string>
    <key>NSBonjourServices</key>
    <array>
        <string>_sonos._tcp</string>
        <string>_airplay._tcp</string>
    </array>
    <key>NSAppTransportSecurity</key>
    <dict>
        <key>NSAllowsLocalNetworking</key>
        <true/>
        <key>NSAllowsArbitraryLoads</key>
        <true/>
    </dict>
    <key>NSHighResolutionCapable</key>
    <true/>
</dict>
</plist>
PLIST

echo "Ad-hoc signing ${app}..."
codesign --force --deep --sign - "${app}"
codesign --verify --strict --verbose=2 "${app}"
plutil -lint "${CONTENTS_DIR}/Info.plist"

if [[ "${architecture}" == "$(uname -m)" ]]; then
  mkdir -p "${PWD}/build"
  rm -rf "${PWD}/build/SonosController.app"
  cp -R "${app}" "${PWD}/build/SonosController.app"
fi

echo "Built ${app}"
