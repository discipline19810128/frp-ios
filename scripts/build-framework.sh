#!/usr/bin/env bash
# Build the gomobile-binding Go package into FrpCore.xcframework.
#
# MUST be run on macOS with Xcode installed: gomobile bind refuses to build
# Apple targets on other operating systems ("-target=ios requires Xcode").
#
# Usage:
#   ios/scripts/build-framework.sh [output.xcframework]
#
# Default output: ios/FrpMobile/Frameworks/FrpCore.xcframework
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
IOS_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
OUT="${1:-$IOS_DIR/FrpMobile/Frameworks/FrpCore.xcframework}"

if [[ "$(uname -s)" != "Darwin" ]]; then
  echo "error: gomobile bind -target=ios requires macOS with Xcode" >&2
  exit 1
fi

if ! command -v xcodebuild >/dev/null 2>&1; then
  echo "error: Xcode command line tools not found (xcodebuild missing)" >&2
  exit 1
fi

cd "$IOS_DIR"

GO_BIN="$(command -v go || true)"
if [[ -z "$GO_BIN" ]]; then
  echo "error: go (>= 1.26, see ios/go.mod) is not installed or not in PATH" >&2
  exit 1
fi

export PATH="$(go env GOPATH)/bin:$PATH"

# golang.org/x/mobile is declared as a Go tool in ios/go.mod; this installs
# both gomobile and gobind into $(go env GOPATH)/bin.
if ! command -v gomobile >/dev/null 2>&1 || ! command -v gobind >/dev/null 2>&1; then
  echo "==> installing gomobile and gobind"
  go install golang.org/x/mobile/cmd/gomobile golang.org/x/mobile/cmd/gobind
  export PATH="$(go env GOPATH)/bin:$PATH"
fi

echo "==> building $OUT"
# -target=ios builds a static XCFramework with:
#   ios/arm64            (device)
#   iossimulator/arm64   (Apple Silicon simulator)
#   iossimulator/amd64   (Intel simulator)
# -prefix Frp makes exported symbols FrpCoreStart, FrpCoreStop, ...
gomobile bind \
  -target=ios \
  -prefix Frp \
  -o "$OUT" \
  ./core

echo "==> done: $OUT"
echo "Open ios/FrpMobile/FrpMobile.xcodeproj in Xcode; the framework is linked"
echo "from ios/FrpMobile/Frameworks/FrpCore.xcframework (static, do not embed)."
