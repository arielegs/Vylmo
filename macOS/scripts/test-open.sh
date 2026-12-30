#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
export DEVELOPER_DIR=/Library/Developer/CommandLineTools
mkdir -p .build Tests/Results
run=$(mktemp -d "$PWD/.build/open.XXXXXX")
ditto "${1:-dist/Vylmo.app}" "$run/Vylmo.app"
plutil -replace CFBundleIdentifier -string "com.arielegs.vylmo.open-test.$(uuidgen)" "$run/Vylmo.app/Contents/Info.plist"
codesign --force --sign - "$run/Vylmo.app"
cp Tests/Media/HDR10.mkv "$run/"
cp Resources/Avondlicht.mp4 "$run/Film café.MP4"
for ext in mp3 flac m4a wav opus ogg; do
    ffmpeg -loglevel error -f lavfi -i anullsrc=r=48000:cl=stereo -t 12 "$run/Audio test.$ext"
done
ffmpeg -loglevel error -i Tests/Media/AV1.mkv -map 0:v:0 -c copy "$run/Film.webm"
ffmpeg -loglevel error -i Resources/Avondlicht.mp4 -c copy "$run/Film.mov"
xcrun swiftc -parse-as-library -module-cache-path "$PWD/.build/cache" Tests/OpenMedia.swift -o "$run/Probe"
"$run/Probe" "$run" | tee Tests/Results/open-media.txt
