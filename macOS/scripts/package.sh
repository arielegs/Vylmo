#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
./scripts/build.sh
stage=$(mktemp -d "$PWD/.build/dmg.XXXXXX")
mkdir "$stage/Install" "$stage/Mounted"
ditto dist/Vylmo.app "$stage/Install/Vylmo.app"
ln -s /Applications "$stage/Install/Applications"
cp INSTALL.txt "$stage/Install/"
version=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Resources/Info.plist)
name="Vylmo-$version-arm64.dmg"
hdiutil create -quiet -volname Vylmo -srcfolder "$stage/Install" -fs HFS+ -format UDZO "$stage/$name"
hdiutil verify -quiet "$stage/$name"
hdiutil attach -quiet -readonly -nobrowse -mountpoint "$stage/Mounted" "$stage/$name"
trap 'hdiutil detach -quiet "$stage/Mounted"' EXIT
codesign --verify --deep --strict --verbose "$stage/Mounted/Vylmo.app"
cmp dist/Vylmo.app/Contents/MacOS/PlayerApp "$stage/Mounted/Vylmo.app/Contents/MacOS/PlayerApp"
mv "$stage/$name" dist/
(cd dist && shasum -a 256 "$name" > "$name.sha256")
echo "Verified dist/$name"
