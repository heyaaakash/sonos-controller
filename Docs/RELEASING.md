# Releasing

All verification, screenshot generation, packaging, and checksum creation run locally on macOS.

## Checklist

1. Update `VERSION` (SemVer `MAJOR.MINOR.PATCH`), increment `BUILD_NUMBER`, and add release notes to `CHANGELOG.md` and `Docs/RELEASE_NOTES.md`.
2. Ensure `git status` is clean so `BUILD_INFO.txt` records `source_state=clean`.
3. Run:

```sh
./scripts/prepare-release.sh
```

This runs `./scripts/test.sh`, `./scripts/screenshots.sh`, packages both `arm64` and `x86_64` archives via `./scripts/package.sh`, writes `BUILD_INFO.txt`, and verifies `SHA256SUMS.txt` under `PrivateAssets/<version>/release/`.
4. Tag and publish:

```sh
version="$(<VERSION)"
git tag -a "v${version}" -m "SonosController ${version}"
git push origin "v${version}"
gh release create "v${version}" \
  "PrivateAssets/${version}/release/SonosController-${version}-macos-arm64.zip" \
  "PrivateAssets/${version}/release/SonosController-${version}-macos-x86_64.zip" \
  "PrivateAssets/${version}/release/SHA256SUMS.txt" \
  --title "SonosController v${version}" \
  --notes-file Docs/RELEASE_NOTES.md
```
