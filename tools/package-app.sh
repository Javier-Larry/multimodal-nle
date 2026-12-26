#!/bin/sh
# Builds a local development .app and an ad-hoc signed zip in tools/.cache/dist.
# NOT a distributable preview: the zip has no Python sidecars/uv/runtime, is
# arm64-only on an Apple Silicon Mac, is not notarised and its bundle id is a
# placeholder. Release assets are source archives only.
# Usage: tools/package-app.sh
set -eu

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
# shellcheck disable=SC1091
. tools/env.sh

xcodegen generate
xcodebuild \
  -project MultimodalNLE.xcodeproj \
  -scheme MultimodalNLE \
  -configuration Release \
  -destination 'platform=macOS' \
  -derivedDataPath tools/.cache/DerivedData \
  CODE_SIGNING_ALLOWED=NO \
  build

APP="tools/.cache/DerivedData/Build/Products/Release/MultimodalNLE.app"
DIST="tools/.cache/dist"
ZIP="$DIST/MultimodalNLE-macOS.zip"

test -d "$APP"
rm -rf "$DIST"
mkdir -p "$DIST"
cp -R "$APP" "$DIST/"
# Ad-hoc signing is enough for local use; distribution needs a Developer ID.
codesign --force --deep --sign - "$DIST/MultimodalNLE.app"
ditto -c -k --keepParent "$DIST/MultimodalNLE.app" "$ZIP"
echo "app: $DIST/MultimodalNLE.app"
echo "zip: $ZIP"
