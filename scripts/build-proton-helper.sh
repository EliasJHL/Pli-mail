#!/bin/zsh
# Builds pli-proton (Helpers/ProtonBridge, on vendored hydroxide) as a universal binary and signs it
# to inherit Pli's sandbox. Run by Xcode during the build; usable by hand too.
# Usage: scripts/build-proton-helper.sh <output path> [signing identity, "-" for ad hoc]
set -euo pipefail
cd "$(dirname "$0")/.."
out=${1:?usage: scripts/build-proton-helper.sh <output path> [identity]}
identity=${2:--}
export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"
command -v go >/dev/null || { echo "error: Go is needed to build the Proton helper (brew install go)." >&2; exit 1; }
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
for arch in arm64 amd64; do
  (cd Helpers/ProtonBridge && CGO_ENABLED=0 GOOS=darwin GOARCH=$arch go build -trimpath -ldflags "-s -w" -o "$work/$arch" .)
done
mkdir -p "$(dirname "$out")"
lipo -create -output "$out" "$work/arm64" "$work/amd64"
codesign --force --options runtime --timestamp=none --entitlements Config/ProtonHelper.entitlements --sign "$identity" "$out"
