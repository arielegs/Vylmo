#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build
xcrun clang -O3 scripts/landscape.c -o .build/landscape
.build/landscape | ffmpeg -y -loglevel error -f rawvideo -pix_fmt rgb24 -s 1920x1080 -r 30 -i - \
  -f lavfi -i "sine=frequency=440:sample_rate=48000:duration=12" \
  -af "volume='0.16*exp(-6*mod(t,2))':eval=frame,afade=in:d=0.02" \
  -c:v libx264 -preset veryfast -crf 17 -g 60 -pix_fmt yuv420p -c:a aac -ac 2 -b:a 128k \
  -movflags +faststart .build/Avondlicht.mp4
mv .build/Avondlicht.mp4 Resources/Avondlicht.mp4
