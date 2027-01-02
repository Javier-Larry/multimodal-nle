#!/bin/sh
# Builds a local development .app and an ad-hoc signed zip in tools/.cache/dist.
# The app bundles the DeepSeek Harness web runtime (`tools/.cache/dsh-npm-probe`)
# and the stdio MCP helper (`tools/agent-bridge/nle-mcp.swift`). It is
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

# Build the stdio MCP helper (single-file Foundation binary).
mkdir -p "$ROOT/tools/.cache/agent-bridge" "$ROOT/tools/.cache/swift-module-cache"
HELPER="$ROOT/tools/.cache/agent-bridge/nle-mcp"
xcrun swiftc -O \
  -module-cache-path "$ROOT/tools/.cache/swift-module-cache" \
  "$ROOT/tools/agent-bridge/nle-mcp.swift" \
  -o "$HELPER"

# Resolve the Node runtime used to launch DeepSeek Harness.
NODE_BIN="${NLE_NODE_PATH:-}"
for candidate in \
  "$HOME/.dsh/dsh-runtimes/dsh-primary-runtime/dependencies/node/bin/node" \
  "$HOME/opt/node-v24.19.0-darwin-arm64/bin/node" \
  /opt/homebrew/bin/node \
  /usr/local/bin/node
do
  if [ -z "$NODE_BIN" ] || [ ! -x "$NODE_BIN" ]; then
    if [ -x "$candidate" ]; then
      NODE_BIN="$candidate"
    fi
  fi
done
if [ -z "$NODE_BIN" ]; then
  NODE_BIN="$(command -v node || true)"
fi
if [ -z "$NODE_BIN" ] || [ ! -x "$NODE_BIN" ]; then
  echo "package-app: Node is required to run DeepSeek Harness." >&2
  echo "Set NLE_NODE_PATH to a Node executable (DSH needs ^24.22.3 or >=26.13.1)." >&2
  exit 1
fi
if ! "$NODE_BIN" -e 'const [M,m]=process.versions.node.split(".").map(Number); process.exit((M===24&&m>=22)||(M===26&&m>=13)||M>26?0:1)'; then
  echo "package-app: DeepSeek Harness needs Node ^24.22.3 or >=26.13.1 (got $("$NODE_BIN" --version))." >&2
  echo "Set NLE_NODE_PATH to a compatible Node executable." >&2
  exit 1
fi
DSH_SRC="$ROOT/tools/.cache/dsh-npm-probe/node_modules"
if [ ! -f "$DSH_SRC/@deepseek-ai/dsh/lib/bin.js" ]; then
  echo "package-app: missing DeepSeek Harness npm runtime." >&2
  echo "Install it with:" >&2
  echo "  npm_config_cache=\"$ROOT/tools/.cache/npm-dsh\" npm install --prefix \"$ROOT/tools/.cache/dsh-npm-probe\" --omit=dev @deepseek-ai/dsh@0.4.0-rc.2" >&2
  exit 1
fi

APP="tools/.cache/DerivedData/Build/Products/Release/MultimodalNLE.app"
DIST="tools/.cache/dist"
ZIP="$DIST/MultimodalNLE-macOS.zip"

test -d "$APP"
rm -rf "$DIST"
mkdir -p "$DIST"
cp -R "$APP" "$DIST/"
RES="$DIST/MultimodalNLE.app/Contents/Resources"
mkdir -p "$RES/DSH"
ditto "$DSH_SRC" "$RES/DSH/node_modules"
cp "$NODE_BIN" "$RES/DSH/node"
chmod +x "$RES/DSH/node"
cp "$HELPER" "$RES/nle-mcp"
chmod +x "$RES/nle-mcp"
# The upstream DSH runtime Node is Developer ID signed with library validation
# enabled, which refuses the ad-hoc-signed native .node addons shipped inside
# node_modules (e.g. node-addon-require-builtin). Re-sign our bundled copy
# ad-hoc with library validation disabled, then seal it inside the app.
ENT="$ROOT/tools/.cache/agent-bridge/node-entitlements.plist"
mkdir -p "$(dirname "$ENT")"
cat > "$ENT" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>com.apple.security.cs.allow-jit</key><true/>
<key>com.apple.security.cs.allow-unsigned-executable-memory</key><true/>
<key>com.apple.security.cs.disable-library-validation</key><true/>
</dict></plist>
PLIST
codesign --force --sign - --options runtime --entitlements "$ENT" "$RES/DSH/node"
codesign --force --sign - "$RES/nle-mcp" >/dev/null 2>&1 || true
# Ad-hoc signing is enough for local use; distribution needs a Developer ID.
# Do NOT use --deep here: it would overwrite the Node entitlement above.
codesign --force --sign - "$DIST/MultimodalNLE.app"
ditto -c -k --keepParent "$DIST/MultimodalNLE.app" "$ZIP"
echo "app: $DIST/MultimodalNLE.app"
echo "zip: $ZIP"
