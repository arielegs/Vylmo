#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build Tests/Media
m=Tests/Media
cat > "$m/test.srt" <<'SUB'
1
00:00:00,100 --> 00:00:04,300
Nederlands • spoor 1

2
00:00:04,400 --> 00:00:08,900
Nederlands • na het zoeken
SUB
sed 's/Nederlands/English/g;s/spoor 1/track 2/g;s/na het zoeken/after seek/g' "$m/test.srt" > "$m/en.srt"
ffmpeg -v error -y -i "$m/en.srt" "$m/test.ass"
xcrun clang -O3 Tests/pattern.c -o .build/pattern
.build/pattern | ffmpeg -y -v error -f rawvideo -s 3840x2160 -r 24 -pix_fmt yuv420p10le -i - \
  -i Resources/Avondlicht.mp4 -map 0:v -map 1:a -t 9 -c:a copy -c:v libx265 -preset ultrafast -crf 15 \
  -vf setparams=color_primaries=bt2020:color_trc=smpte2084:colorspace=bt2020nc -color_trc smpte2084 -colorspace bt2020nc -color_primaries bt2020 -color_range tv -tag:v hvc1 \
  -x265-params 'pools=4:frame-threads=2:log-level=error:keyint=24:colorprim=bt2020:transfer=smpte2084:colormatrix=bt2020nc:hdr10=1:repeat-headers=1:master-display=G(13250,34500)B(7500,3000)R(34000,16000)WP(15635,16450)L(10000000,50):max-cll=1000,250' "$m/HDR10.mp4"
ffmpeg -v error -y -i "$m/HDR10.mp4" -f lavfi -i 'sine=frequency=250:duration=9:sample_rate=48000' \
  -i "$m/test.srt" -i "$m/test.ass" -map 0:v -map 0:a -map 1:a -map 2:s -map 3:s -c copy \
  -filter:a:1 'volume=0.03' -c:a:1 ac3 -ac:a:1 2 -metadata:s:a:0 language=nld -metadata:s:a:1 language=eng \
  -metadata:s:s:0 language=nld -metadata:s:s:1 language=eng -disposition:s:0 default "$m/HDR10.mkv"
ffmpeg -v error -y -i Resources/Avondlicht.mp4 -t 9 -vf 'fps=24,scale=3840:2160,format=yuv420p10le,setparams=color_primaries=bt709:color_trc=bt709:colorspace=bt709' \
  -c:v libsvtav1 -svtav1-params 'lp=4:color-primaries=1:transfer-characteristics=1:matrix-coefficients=1' -preset 9 -crf 28 -g 24 -color_trc bt709 -colorspace bt709 -color_primaries bt709 -c:a copy "$m/AV1.mkv"
for f in "$m/"*.mkv "$m/"*.mp4; do
  ffprobe -v error -show_entries stream=codec_name,profile,pix_fmt,color_transfer,color_primaries,width,height -of compact "$f"
done
