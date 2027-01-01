#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
export DEVELOPER_DIR=/Library/Developer/CommandLineTools
root="$PWD"
stage="$root/.build/fullscreen"
mkdir -p Tests/Results "$stage/scripts" "$stage/.build"
cp -R Package.swift Resources Sources "$stage/"
cp scripts/{bundle.py,build.sh} "$stage/scripts/"
cp Tests/Media/HDR10.mkv "$stage/"
cp Tests/FullscreenProbe.swift "$stage/Sources/PlayerApp/"
cd "$stage"
python3 - <<'PY'
from pathlib import Path
for name,old,new in [
    ('LocalPlayerApp','player.test?.mark("activated")','Task { @MainActor in await FullscreenProbe.run() }'),
    ('VideoView','drawable.addPresentedHandler { [weak view] _ in','drawable.addPresentedHandler { [weak view] shown in\n            let t = shown.presentedTime\n            DispatchQueue.main.async { if t > 0 { FullscreenProbe.times.append(t) } }'),
    ('VideoView','output.drawableSize =','FullscreenProbe.allocations += 1\n            output.drawableSize =')]:
    p=Path('Sources/PlayerApp/'+name+'.swift')
    code=p.read_text()
    assert code.count(old)==1
    p.write_text(code.replace(old,new))
PY
plutil -replace CFBundleIdentifier -string "com.arielegs.vylmo.fulltest.$(uuidgen)" Resources/Info.plist
VYLMO_TEST_DEMO=1 ./scripts/build.sh > build.log 2>&1 || { grep -A4 'error:' build.log; exit 1; }
./dist/Vylmo.app/Contents/MacOS/PlayerApp | tee "$root/Tests/Results/fullscreen.txt"
grep -q '^PASS' "$root/Tests/Results/fullscreen.txt"
