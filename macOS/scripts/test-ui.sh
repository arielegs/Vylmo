#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
export DEVELOPER_DIR=/Library/Developer/CommandLineTools
mkdir -p .build Tests/Results
root="$PWD"
stage="$root/.build/ui-m4"
mkdir -p "$stage/scripts" "$stage/.build"
cp -R Package.swift Resources Sources "$stage/"
cp scripts/{bundle.py,build.sh} "$stage/scripts/"
cp Tests/Media/HDR10.mkv "$stage/"
cp Tests/UIProbe.swift "$stage/Sources/PlayerApp/"
cd "$stage"
sed -i '' '/NSApp.activate(ignoringOtherApps: true)/a\
        Task { @MainActor in await UIProbe.run() }
' Sources/PlayerApp/LocalPlayerApp.swift
plutil -replace CFBundleIdentifier -string "com.arielegs.vylmo.uitest.$(uuidgen)" Resources/Info.plist
VYLMO_TEST_DEMO=1 ./scripts/build.sh > build.log 2>&1 || { grep -A4 'error:' build.log; exit 1; }
export PLAYER_RESULTS="$root/Tests/Results"
cp Resources/Avondlicht.mp4 "Tweede clip.mp4"
/usr/bin/python3 - <<'PYTHON' | tee "$PLAYER_RESULTS/ui.txt"
import subprocess
subprocess.run(["./dist/Vylmo.app/Contents/MacOS/PlayerApp"],timeout=60,check=True)
PYTHON
grep -q '^RESULT PASS' "$PLAYER_RESULTS/ui.txt"
