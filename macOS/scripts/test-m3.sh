#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build Tests/Results
root="$PWD"
stage=$(mktemp -d "$root/.build/m3.XXXXXX")
mkdir -p "$stage/scripts" "$stage/Series/"{A,B}
cp -R Package.swift Resources Sources "$stage/"
cp scripts/{bundle.py,build.sh} "$stage/scripts/"
cp Tests/LibraryProbe.swift "$stage/Sources/PlayerApp/"
cd "$stage"
sed -i '' '/NSApp.activate(ignoringOtherApps: true)/a\
        Task { @MainActor in await LibraryProbe.run() }
' Sources/PlayerApp/LocalPlayerApp.swift
plutil -replace CFBundleIdentifier -string "com.arielegs.vylmo.test.$(uuidgen)" Resources/Info.plist
VYLMO_TEST_DEMO=1 ./scripts/build.sh > build.log 2>&1 || { grep -A4 'error:' build.log; exit 1; }
for name in "A/Deel 2" "A/Deel 10" "B/Deel 2"; do cp Resources/Avondlicht.mp4 "Series/$name.mp4"; done
exe="./dist/Vylmo.app/Contents/MacOS/PlayerApp"
"$exe" | tee "$root/Tests/Results/m3.txt"
"$exe" --restart | tee -a "$root/Tests/Results/m3.txt"
grep -q 'PASS Preferences' "$root/Tests/Results/m3.txt"
