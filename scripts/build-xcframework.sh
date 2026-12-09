#!/usr/bin/env bash
set -euo pipefail

# Builds Frameworks/Utreexod.xcframework from the utreexod Go repository's
# ./mobile package. Must be run on macOS with Xcode and Go >= 1.26 installed.
#
# Usage:
#   ./scripts/build-xcframework.sh [path/to/utreexod]

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
IOS_REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
UTREEXOD_DIR="${1:-$IOS_REPO_ROOT/../utreexod-mobile}"
OUTPUT_DIR="$IOS_REPO_ROOT/Frameworks"
OUTPUT_XCFRAMEWORK="$OUTPUT_DIR/Utreexod.xcframework"

if [[ "$(uname -s)" != "Darwin" ]]; then
  echo "error: Utreexod.xcframework must be built on macOS with Xcode (use GitHub Actions workflow .github/workflows/build-ios.yml on Linux)." >&2
  exit 1
fi

if [[ ! -d "$UTREEXOD_DIR/mobile" ]]; then
  echo "error: could not find $UTREEXOD_DIR/mobile" >&2
  exit 1
fi

mkdir -p "$OUTPUT_DIR"

export PATH="$(go env GOPATH)/bin:$PATH"
if ! command -v gomobile >/dev/null 2>&1 || ! command -v gobind >/dev/null 2>&1; then
  echo "==> Installing gomobile & gobind..."
  go install golang.org/x/mobile/cmd/gomobile@latest
  go install golang.org/x/mobile/cmd/gobind@latest
  gomobile init
fi

echo "==> Preparing utreexod module for gomobile bind..."
pushd "$UTREEXOD_DIR" >/dev/null

# Preserve local go.mod/go.sum if running against a developer checkout.
BACKUP_MOD="$(mktemp)"
BACKUP_SUM="$(mktemp)"
cp go.mod "$BACKUP_MOD"
cp go.sum "$BACKUP_SUM"
cleanup() {
  cp "$BACKUP_MOD" "$UTREEXOD_DIR/go.mod" || true
  cp "$BACKUP_SUM" "$UTREEXOD_DIR/go.sum" || true
  rm -f "$BACKUP_MOD" "$BACKUP_SUM"
}
trap cleanup EXIT

# gomobile bind in module mode requires golang.org/x/mobile/bind in go.mod.
go get golang.org/x/mobile/bind@latest

echo "==> Running gomobile bind -> $OUTPUT_XCFRAMEWORK"
rm -rf "$OUTPUT_XCFRAMEWORK"
gomobile bind \
  -v \
  -target=ios \
  -iosversion=16.0 \
  -prefix=Utreexod \
  -ldflags="-s -w" \
  -o "$OUTPUT_XCFRAMEWORK" \
  ./mobile

popd >/dev/null

echo "==> Built $OUTPUT_XCFRAMEWORK"
ls -lh "$OUTPUT_XCFRAMEWORK"
