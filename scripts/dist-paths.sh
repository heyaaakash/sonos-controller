#!/bin/zsh
# Source after changing to the repository root. Shared private output paths.
version="$(<VERSION)"
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "Invalid VERSION" >&2; exit 1; }
architecture="${SONOS_ARCH:-$(uname -m)}"
[[ "$architecture" == arm64 || "$architecture" == x86_64 ]] || { echo "Unsupported SONOS_ARCH: $architecture" >&2; exit 1; }

sonos_dist_root="${SONOS_OUTPUT_ROOT:-${PWD}/PrivateAssets}"
sonos_dist_root="${sonos_dist_root:A}"
version_dir="${sonos_dist_root}/${version}"
app_dir="${version_dir}/apps/${architecture}"
app="${app_dir}/SonosController.app"
packages_dir="${version_dir}/packages"
release_dir="${version_dir}/release"
media_dir="${sonos_dist_root}/media"
other_dir="${sonos_dist_root}/other"
