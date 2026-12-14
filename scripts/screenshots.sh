#!/bin/zsh
set -euo pipefail

cd "${0:A:h}/.."
if [[ -z "${SDKROOT:-}" && -d /Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk && ! -d /Applications/Xcode.app ]]; then
  export SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk
fi
export SDKROOT="${SDKROOT:-$(xcrun --show-sdk-path)}"

swift build -c debug --product SonosKit
BIN_DIR="$(swift build -c debug --show-bin-path)"

mkdir -p .build/screenshots screenshots
swiftc -swift-version 6 -parse-as-library -D SCREENSHOT_RENDERER \
  -sdk "$SDKROOT" \
  -target arm64-apple-macos14.4 \
  -I "$BIN_DIR" \
  -L "$BIN_DIR" \
  -lSonosKit \
  Sources/SonosControllerApp/*.swift \
  Sources/SonosControllerApp/Views/*.swift \
  Sources/SonosControllerApp/Views/Sections/*.swift \
  Tests/ScreenshotRenderer/ScreenshotRenderer.swift \
  -o .build/screenshots/ScreenshotRenderer

.build/screenshots/ScreenshotRenderer "${PWD}/screenshots"
echo "Screenshots generated from sample data in screenshots/."
