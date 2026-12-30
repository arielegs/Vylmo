#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
export DEVELOPER_DIR=/Library/Developer/CommandLineTools
export BREW_ROOT="$(brew --prefix)"
export MPV_PREFIX="$BREW_ROOT/opt/mpv"
test -f "$MPV_PREFIX/include/mpv/client.h" || { echo "Install libmpv with brew install mpv"; exit 1; }
mkdir -p .build dist
test -s Resources/Avondlicht.mp4 || ./scripts/demo.sh
swift build -c release
stage=$(mktemp -d "$PWD/.build/package.XXXXXX")
app="$stage/Vylmo.app"
mkdir -p "$app/Contents/"{MacOS,Resources} "$stage/Player.iconset"
cp Resources/Info.plist "$app/Contents/"
cp .build/release/PlayerApp "$app/Contents/MacOS/"
cp Resources/Avondlicht.mp4 "$app/Contents/Resources/"
for n in 16 32 128 256 512; do
  sips -z "$n" "$n" Resources/Icon.png --out "$stage/Player.iconset/icon_${n}x${n}.png" >/dev/null
  sips -z "$((2*n))" "$((2*n))" Resources/Icon.png --out "$stage/Player.iconset/icon_${n}x${n}@2x.png" >/dev/null
done
iconutil -c icns "$stage/Player.iconset" -o "$app/Contents/Resources/Player.icns"
/usr/bin/python3 scripts/bundle.py "$app"
codesign --force --sign - "$app"
codesign --verify --deep --strict --verbose=2 "$app" 2>"$stage/verify.log" || { cat "$stage/verify.log"; exit 1; }
if [[ -e "dist/Vylmo.app" ]]; then mv "dist/Vylmo.app" "$stage/previous.app"; fi
mv "$app" dist/
echo "Built $PWD/dist/Vylmo.app"
