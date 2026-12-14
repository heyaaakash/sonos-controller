#!/bin/zsh
set -euo pipefail

cd "${0:A:h}/.."
source_icon="${PWD}/Resources/AppIcon.png"
iconset="${PWD}/Resources/SonosController.iconset"
rm -rf "${iconset}"
mkdir -p "${iconset}"

for size in 16 32 128 256 512; do
  sips -z "${size}" "${size}" "${source_icon}" \
    --out "${iconset}/icon_${size}x${size}.png" >/dev/null
  retina_size=$((size * 2))
  sips -z "${retina_size}" "${retina_size}" "${source_icon}" \
    --out "${iconset}/icon_${size}x${size}@2x.png" >/dev/null
done

iconutil --convert icns "${iconset}" --output "${PWD}/Resources/SonosController.icns"
echo "Built Resources/SonosController.iconset and Resources/SonosController.icns"
