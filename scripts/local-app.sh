#!/bin/bash
# Build this checkout as "Hex Test.app" (own bundle ID, data and permissions),
# sign it with a local Apple Development certificate so macOS permissions
# survive rebuilds, and install it in /Applications.
#
# Usage: scripts/local-app.sh [--skip-build]
# Needs Xcode, cmake and rustup. HEX_SIGN_ID picks a signing identity.
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$root"
built="$root/target/app/Hex Test.app"
installed="/Applications/Hex Test.app"
export PATH="$HOME/.local/bin:$HOME/.cargo/bin:$PATH"
export CARGO_NET_GIT_FETCH_WITH_CLI=true
if [ -z "${DEVELOPER_DIR:-}" ] && [ -d /Applications/Xcode.app ]; then
  export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
fi
# Rune, the UI library, pins this in its rust-toolchain.toml; older Cargo
# versions cannot read its manifests ("no matching package named `rune`").
export RUSTUP_TOOLCHAIN="${RUSTUP_TOOLCHAIN:-1.99.1}"

if [ "${1:-}" != --skip-build ]; then
  command -v cmake >/dev/null || { echo "cmake is missing: uv tool install cmake" >&2; exit 1; }
  rustup run "$RUSTUP_TOOLCHAIN" cargo --version >/dev/null 2>&1 ||
    rustup toolchain install "$RUSTUP_TOOLCHAIN" --profile minimal --no-self-update
  HEX_TEST_BUILD=1 "$root/scripts/build-app.sh"
fi

identity="${HEX_SIGN_ID:-$(security find-identity -v -p codesigning | awk '/"Apple Development:/ {print $2; exit}')}"
if [ -z "$identity" ]; then
  echo "No Apple Development certificate: keeping the ad-hoc signature, so macOS asks for permissions after each rebuild." >&2
else
  codesign --force --sign "$identity" "$built/Contents/Library/HexMicrophone.driver"
  codesign --force --sign "$identity" --identifier anomaly.hex.test.scrawl-helper "$built/Contents/MacOS/scrawl-helper"
  codesign --force --sign "$identity" --entitlements "$root/.github/release/hex.entitlements" "$built"
fi
codesign --verify --deep --strict "$built"

staged="/Applications/.Hex Test.app.installing"
rm -rf "$staged"
ditto "$built" "$staged"
pkill -TERM -f 'Hex Test.app/Contents/MacOS/hex' || true
for _ in $(seq 1 20); do
  pgrep -f 'Hex Test.app/Contents/MacOS/hex' >/dev/null || break
  sleep 0.5
done
if pgrep -f 'Hex Test.app/Contents/MacOS/hex' >/dev/null; then
  echo "Hex Test did not quit; quit it and run again with --skip-build." >&2
  exit 1
fi
rm -rf "$installed"
mv "$staged" "$installed"
open "$installed"
echo "Installed $installed ($(git rev-parse --short HEAD))"
