#!/bin/zsh
set -euo pipefail

cd "${0:A:h}/.."
source ./scripts/dist-paths.sh
[[ $# == 0 ]] || { echo "Usage: $0" >&2; exit 1; }

./scripts/test.sh
./scripts/screenshots.sh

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
cp Docs/RELEASE_NOTES.md "$stage/RELEASE_NOTES.md"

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
} > "$stage/BUILD_INFO.txt"

(cd "$stage"; shasum -a 256 SonosController-*.zip RELEASE_NOTES.md BUILD_INFO.txt > SHA256SUMS.txt; shasum -a 256 -c SHA256SUMS.txt)

mkdir -p "$version_dir"
rm -rf -- "$release_dir"
mv "$stage" "$release_dir"
echo "Prepared $release_dir ($source_state source). No tag or GitHub release created."
