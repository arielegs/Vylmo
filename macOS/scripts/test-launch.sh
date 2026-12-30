#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p Tests/Results .build
run=$(mktemp -d "$PWD/.build/launch.XXXXXX")
touch "$run/result" "$run/log"
open -n -W --stdout "$run/result" --stderr "$run/log" "$PWD/dist/Vylmo.app" \
    --args --self-test --media "$PWD/Tests/Media/HDR10.mkv"
/usr/bin/python3 - "$run/result" <<'PY'
import json,sys,pathlib
data=json.loads(pathlib.Path(sys.argv[1]).read_text())
pathlib.Path("Tests/Results/launch.json").write_text(json.dumps(data,indent=2,sort_keys=True)+"\n")
print(data["result"],data["timingSeconds"])
if not (data["result"]=="PASS" and data["keyAtFirstPoll"] and data["visibleAtFirstPoll"] and data["timingSeconds"]["view"]<5):
    sys.exit("Window did not open on time or was not active")
PY
