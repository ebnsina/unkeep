#!/bin/bash
# Builds dist/Unkeep.app. With --install, also copies it to Applications and links the `unkeep` command.
#   UNKEEP_CONFIG         release (default) or debug, which can show sample data
#   UNKEEP_ARCHS          such as "arm64 x86_64"; this Mac's own by default
#   UNKEEP_PUBLIC         1 leaves out the licensed Timeless font
#   UNKEEP_SIGN_IDENTITY  a certificate name; without it the app is signed for this Mac only
set -euo pipefail
cd "$(dirname "$0")/.."

flags=(-c "${UNKEEP_CONFIG:-release}")
for arch in ${UNKEEP_ARCHS:-}; do flags+=(--arch "$arch"); done
swift build "${flags[@]}"
bin="$(swift build "${flags[@]}" --show-bin-path)"
app="dist/Unkeep.app"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Helpers" "$app/Contents/Resources/Fonts"
cp "$bin/UnkeepApp" "$app/Contents/MacOS/Unkeep"
cp "$bin/UnkeepCLI" "$app/Contents/Helpers/unkeep"
cp Sources/UnkeepApp/Fonts/* "$app/Contents/Resources/Fonts/"
[[ "${UNKEEP_PUBLIC:-}" == 1 ]] && rm -f "$app/Contents/Resources/Fonts/"Timeless*
cp LICENSE "$app/Contents/Resources/"
cp scripts/Info.plist "$app/Contents/Info.plist"

iconset="$(mktemp -d)/Unkeep.iconset"
swift scripts/icon.swift "$iconset"
iconutil -c icns "$iconset" -o "$app/Contents/Resources/Unkeep.icns"
rm -rf "$(dirname "$iconset")"

# Drops debug symbols, which name folders on the Mac that built it.
[[ "${UNKEEP_CONFIG:-release}" == release ]] && strip -Sx "$app/Contents/MacOS/Unkeep" "$app/Contents/Helpers/unkeep"

# Signed for this Mac only ("-"), macOS asks for Full Disk Access again after each rebuild.
identity="${UNKEEP_SIGN_IDENTITY:--}"
codesign --force --options runtime --sign "$identity" "$app/Contents/Helpers/unkeep"
codesign --force --options runtime --sign "$identity" "$app"
echo "Built $app"

if [[ "${1:-}" == "--install" ]]; then
  rm -rf "/Applications/Unkeep.app"
  cp -R "$app" /Applications/
  mkdir -p "$HOME/.local/bin"
  ln -sf "/Applications/Unkeep.app/Contents/Helpers/unkeep" "$HOME/.local/bin/unkeep"
  echo "Installed. Open Unkeep from Applications, or run: unkeep --help"
fi
