#!/bin/bash
# Tests, then builds dist/Unkeep.dmg for Apple silicon and Intel, without the licensed Timeless font.
#   UNKEEP_SIGN_IDENTITY  "Developer ID Application: ..." (optional; without it macOS warns people on first open)
#   NOTARY_PROFILE        notarytool keychain profile (required with UNKEEP_SIGN_IDENTITY)
set -euo pipefail
cd "$(dirname "$0")/.."

swift test
UNKEEP_ARCHS="arm64 x86_64" UNKEEP_PUBLIC=1 ./scripts/build-app.sh
codesign --verify --deep --strict dist/Unkeep.app

stage="$(mktemp -d)"
trap 'rm -rf "$stage"' EXIT
cp -R dist/Unkeep.app "$stage/"
ln -s /Applications "$stage/Applications"
hdiutil create -volname Unkeep -srcfolder "$stage" -format ULFO -ov -quiet dist/Unkeep.dmg

if [[ -n "${UNKEEP_SIGN_IDENTITY:-}" ]]; then
  : "${NOTARY_PROFILE:?Set NOTARY_PROFILE together with UNKEEP_SIGN_IDENTITY}"
  codesign --timestamp --sign "$UNKEEP_SIGN_IDENTITY" dist/Unkeep.dmg
  xcrun notarytool submit dist/Unkeep.dmg --keychain-profile "$NOTARY_PROFILE" --wait
  xcrun stapler staple dist/Unkeep.dmg
else
  echo "Not signed with a Developer ID: macOS will warn people on first open." >&2
fi
ls -lh dist/Unkeep.dmg
