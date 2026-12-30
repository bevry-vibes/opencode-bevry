#!/bin/bash
# Build this fork as "OpenCode (Bevry)", a standalone app bundle beside the upstream
# "OpenCode Dev.app" and "/Applications/OpenCode.app". It has its own bundle id, URL scheme,
# and support folder (rune-opencode.bevry), so it can run beside upstream apps without sharing
# state.
#
# Usage: scripts/bevry-app.sh
# Output: ~/Applications/OpenCode (Bevry).app (override with OPENCODE_BEVRY_APP)
# Environment:
#   OPENCODE_BEVRY_PROFILE   Cargo profile (default: dev-fast; release-thin for a release build)
#   OPENCODE_BEVRY_VERSION   App version (default: 0.0.1-bevry-<short commit>)
#   OPENCODE_BEVRY_OUTPUT    Build folder (default: ~/Library/Caches/opencode-bevry/app-build)
#   OPENCODE_BEVRY_APP       Installed app path (default: ~/Applications/OpenCode (Bevry).app)
#   OPENCODE_BEVRY_SIGN_IDENTITY  Signing identity (default: Bevry Self-Signing)
#   OPENCODE_RUNE_BUNDLE_CLI 0 skips bundling npm opencode-cli (default: 1; bundles the official CLI)
set -euo pipefail

ROOT=$(cd "$(dirname "$0")/.." && pwd)
cd "$ROOT"
commit=$(git rev-parse --short=12 HEAD 2>/dev/null || echo unknown)
version="${OPENCODE_BEVRY_VERSION:-0.0.1-bevry-$commit}"
profile="${OPENCODE_BEVRY_PROFILE:-dev-fast}"
out="${OPENCODE_BEVRY_OUTPUT:-$HOME/Library/Caches/opencode-bevry/app-build}"
dest="${OPENCODE_BEVRY_APP:-$HOME/Applications/OpenCode (Bevry).app}"

# build-app.sh looks under \$CARGO_TARGET_DIR or packages/desktop/target; this machine
# redirects cargo's target dir via ~/.cargo/config.toml, so resolve it through cargo.
if [ -z "${CARGO_TARGET_DIR:-}" ]; then
  CARGO_TARGET_DIR=$(cargo metadata --format-version 1 --no-deps --manifest-path "$ROOT/packages/desktop/Cargo.toml" | python3 -c 'import json,sys; print(json.load(sys.stdin)["target_directory"])')
  export CARGO_TARGET_DIR
fi
export CARGO_BUILD_TARGET_DIR="$CARGO_TARGET_DIR"

export OPENCODE_RUNE_VERSION="$version"
export OPENCODE_RUNE_BUILD_CHANNEL=local
export OPENCODE_RUNE_APP_NAME="OpenCode (Bevry)"
export OPENCODE_RUNE_EXECUTABLE="OpenCode (Bevry)"
export OPENCODE_RUNE_WINDOW_TITLE="OpenCode (Bevry)"
export OPENCODE_RUNE_BUNDLE_ID="ai.opencode.bevry"
export OPENCODE_RUNE_URL_SCHEME="opencode-bevry"
export OPENCODE_RUNE_PROFILE="$profile"
export OPENCODE_RUNE_PACKAGED=1
export OPENCODE_RUNE_PGO_USE=0
export OPENCODE_NO_PGO=1
export OPENCODE_RUNE_KEEP_SYMBOLS="${OPENCODE_RUNE_KEEP_SYMBOLS:-1}"
export OPENCODE_RUNE_BUNDLE_CLI="${OPENCODE_RUNE_BUNDLE_CLI:-1}"
export OPENCODE_RUNE_LAYERS=0
export OPENCODE_RUNE_SQUIRREL_BRIDGE=0
export OPENCODE_RUNE_LEGACY_MACOS_TRAMPOLINE=0

mkdir -p "$out"
bash packages/desktop/apps/desktop/scripts/build-app.sh "$out"
built="$out/OpenCode (Bevry).app"
[ -d "$built" ] || { echo "bevry-app: build output missing: $built" >&2; exit 1; }

identity="${OPENCODE_BEVRY_SIGN_IDENTITY:-Bevry Self-Signing}"
keychain="$HOME/Library/Keychains/login.keychain-db"
if [ "${OPENCODE_BEVRY_SIGN:-1}" != 0 ] && security find-certificate -c "$identity" -p "$keychain" >/dev/null 2>&1; then
  echo "bevry-app: signing with $identity"
  codesign --force --deep --sign "$identity" --keychain "$keychain" --timestamp=none --options runtime "$built"
else
  echo "bevry-app: identity $identity not found; keeping ad-hoc signature"
fi
codesign --verify --deep --strict "$built"

mkdir -p "$(dirname "$dest")"
rm -rf "$dest"
ditto "$built" "$dest"
lsregister="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"
[ -x "$lsregister" ] && "$lsregister" -f "$dest" >/dev/null 2>&1 || true

mkdir -p "$HOME/Library/Caches/opencode-bevry"
python3 - "$HOME/Library/Caches/opencode-bevry/last-build.json" "$commit" "$version" "$profile" <<'PY'
import json, sys, time
json.dump({"commit": sys.argv[2], "version": sys.argv[3], "profile": sys.argv[4], "builtAt": int(time.time())}, open(sys.argv[1], "w"))
PY
echo "bevry-app: installed $dest"
echo "bevry-app: profile rune-opencode.bevry; version $version ($profile)"
