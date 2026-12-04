#!/bin/sh
# Builds an ad-hoc signed macOS app for Apple silicon into release/mac-arm64/ (local use, not notarized).
# The game and wiki images are gitignored, so the missing ones are fetched first.
set -e
cd "$(dirname "$0")/.."
[ "$(uname -s)" = Darwin ] || { echo "build-mac.sh must run on macOS." >&2; exit 1; }
[ -d node_modules ] || { echo "Run 'npm ci' first." >&2; exit 1; }

# npm skips install scripts for some setups, which leaves Electron without its binary.
[ -d node_modules/electron/dist ] || node node_modules/electron/install.js

# fetch-atlas.mjs rewrites tracked files (data/atlas.json, docs/atlas-license.txt): put them back,
# so refuse to start while they hold local changes that would be lost.
if [ ! -d src/renderer/public/images/atlas ]; then
  git diff --quiet -- data/atlas.json docs/atlas-license.txt ||
    { echo "data/atlas.json or docs/atlas-license.txt has local changes: commit or stash them first." >&2; exit 1; }
  node scripts/fetch-atlas.mjs
  git checkout -- data/atlas.json docs/atlas-license.txt
fi
[ -d src/renderer/public/images/reference ] || node scripts/fetch-reference-images.mjs
if [ -z "$(ls src/renderer/public/images/items 2>/dev/null)" ]; then
  # fetch-item-images.mjs writes WebP through ffmpeg; Homebrew's default ffmpeg is built without libwebp.
  ffmpeg -hide_banner -encoders 2>/dev/null | grep -q libwebp ||
    { echo "fetch-item-images.mjs needs an ffmpeg with libwebp on PATH (check: ffmpeg -encoders | grep libwebp)." >&2; exit 1; }
  node scripts/fetch-item-images.mjs
fi

npm run build
# Use a native icon on macOS 26+ so the system does not add a light backing.
# Command Line Tools or older Xcode builds can still use the original PNG.
icon=build/icon.png
sdk_major=$(xcrun --sdk macosx --show-sdk-version 2>/dev/null | cut -d. -f1)
if [ "${sdk_major:-0}" -ge 26 ] && xcrun --find actool >/dev/null 2>&1; then
  icon_dir=$(mktemp -d "${TMPDIR:-/tmp}/hyrule-tracker-icon.XXXXXX")
  trap 'rm -rf "$icon_dir"' EXIT
  icon="$icon_dir/Icon.icon"
  mkdir -p "$icon/Assets"
  cp build/macos-icon/icon.json "$icon/icon.json"
  cp build/icon.png "$icon/Assets/artwork.png"
fi
CSC_IDENTITY_AUTO_DISCOVERY=false npx electron-builder --mac dir --arm64 -c.mac.identity=null "-c.mac.icon=$icon" --publish never
codesign --force --deep -s - "release/mac-arm64/Hyrule Tracker.app"
