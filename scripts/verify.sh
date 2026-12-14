#!/bin/zsh
set -euo pipefail

cd "${0:A:h}/.."
./scripts/test.sh
./scripts/screenshots.sh
./scripts/package.sh
echo "Verification complete."
